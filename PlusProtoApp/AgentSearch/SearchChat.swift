import SwiftUI

/// Ход ленты агентского поиска: запрос пользователя и ответ агента на него.
struct ChatTurn: Identifiable, Equatable {
    let id: Int
    let query: String
    var blocks: [AnswerBlock] = []
    /// Чем заняты, пока показать нечего; `nil` — статуса нет
    var status: String? = nil
    var isFinished = false
}

/// Лента агентского поиска — разговор с агентом (docs/AGENT_SEARCH.md). Каждый отправленный
/// запрос — ход, и на каждый отвечает агент, с прежними ходами перед глазами. Деления
/// на «найти по названию» и «поговорить» нет (решение пользователя 2026-12-28: «просто
/// веди диалог с контекстом и деталями всегда»): правила и модель-диспетчер, которые
/// отправляли короткий запрос в поиск по ключевым словам, ошибались на продолжениях
/// разговора и давали бедный ответ — карусели без единого слова.
///
/// Живёт в корне, как `SearchState`, и до перезапуска приложения: выход из поиска ленту
/// не стирает. Длина ограничена (`turnLimit`) — старые ходы уходят.
@MainActor
@Observable
final class SearchChat {
    private(set) var turns: [ChatTurn] = []

    /// Сколько ходов держим: лента на сессию, но не бесконечная (решение пользователя
    /// 2026-12-25 — «хранить лог, но недолго»).
    static let turnLimit = 20

    /// Кто отвечает: Claude, если в `APIKeys` вписан ключ; без ключа и с флагом
    /// `-debugAgentMock 1` — заготовленные ответы. Пустой ключ — рабочее состояние.
    @ObservationIgnored private lazy var claude: ClaudeAgentResponder? =
        APIKeys.claude.isEmpty ? nil : ClaudeAgentResponder(apiKey: APIKeys.claude)
    @ObservationIgnored private let mock = MockAgentResponder()

    private var isMock: Bool {
        UserDefaults.standard.bool(forKey: "debugAgentMock") || claude == nil
    }

    private var responder: AgentResponder {
        if !isMock, let claude { return claude }
        return mock
    }

    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var nextID = 0

    /// Время идущего хода — для журнала (`AgentJournal`): начало и первый показанный блок.
    private struct TurnClock {
        let id: Int
        let start = Date.now
        var firstBlock: Date?
    }

    @ObservationIgnored private var clock: TurnClock?

    var isEmpty: Bool { turns.isEmpty }

    /// Отправить запрос в ленту. Прежний незаконченный ход обрывается на том, что успел.
    func send(_ raw: String, search: SearchState) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        finishCurrent()

        let id = nextID
        nextID += 1
        // История для агента — до нового хода: себя в ней он видеть не должен.
        let history = turns
        turns.append(ChatTurn(id: id, query: text))
        if turns.count > Self.turnLimit {
            turns.removeFirst(turns.count - Self.turnLimit)
        }
        clock = TurnClock(id: id)
        AgentJournal.turn = id
        AgentJournal.log("query", turn: id, [
            "text": text,
            "history": history.count,
            "model": AgentModel.current.rawValue,
            "mock": isMock,
        ])

        task = Task { [weak self] in
            await self?.ask(text, in: id, history: history, search: search)
            guard !Task.isCancelled else { return }
            self?.update(id) { $0.status = nil; $0.isFinished = true }
            self?.logDone(id, interrupted: false)
        }
    }

    /// Стереть ленту — новый разговор.
    func clear() {
        task?.cancel()
        task = nil
        turns = []
    }

    // MARK: Ответ агента

    private func ask(_ text: String, in id: Int, history: [ChatTurn], search: SearchState) async {
        for await event in responder.respond(to: text, history: history, search: search) {
            guard !Task.isCancelled else { return }
            apply(event, to: id)
        }
    }

    private func apply(_ event: AgentEvent, to id: Int) {
        switch event {
        case .status(let status):
            var changed = false
            update(id) { turn in
                changed = turn.status != status
                turn.status = status
            }
            if changed { AgentJournal.log("status", turn: id, ["text": status]) }
        case .block(let block):
            update(id) { $0.status = nil; $0.blocks.append(block) }
            noteBlocks(id)
        case .blocks(let blocks):
            update(id) { turn in
                // Пустой набор — ответ отброшен: статус остаётся за тем, кто его ставит.
                if !blocks.isEmpty { turn.status = nil }
                turn.blocks = blocks
            }
            noteBlocks(id)
        }
    }

    // MARK: Служебное

    private func finishCurrent() {
        task?.cancel()
        task = nil
        guard let last = turns.last, !last.isFinished else { return }
        update(last.id) { $0.status = nil; $0.isFinished = true }
        logDone(last.id, interrupted: true)
    }

    // MARK: Журнал

    /// Когда на экране появился первый блок ответа. Ответ отброшен — отсчёт заново.
    private func noteBlocks(_ id: Int) {
        guard clock?.id == id, let turn = turns.first(where: { $0.id == id }) else { return }
        if turn.blocks.isEmpty {
            clock?.firstBlock = nil
        } else if clock?.firstBlock == nil {
            clock?.firstBlock = .now
        }
    }

    /// Итог хода: что увидел человек и сколько ждал.
    private func logDone(_ id: Int, interrupted: Bool) {
        guard let clock, clock.id == id, let turn = turns.first(where: { $0.id == id }) else { return }
        AgentJournal.log("done", turn: id, [
            "ms": AgentJournal.milliseconds(since: clock.start),
            "first_block_ms": clock.firstBlock.map { AgentJournal.milliseconds(since: clock.start, to: $0) } ?? -1,
            "interrupted": interrupted,
            "blocks": AgentJournal.describe(turn.blocks),
        ])
    }

    private func update(_ id: Int, _ change: (inout ChatTurn) -> Void) {
        guard let index = turns.firstIndex(where: { $0.id == id }) else { return }
        change(&turns[index])
    }
}
