import Foundation

/// Журнал диалогов агентского поиска (правка пользователя 2026-12-25: по живым диалогам
/// разбирать ответы агента и править инструкцию). Каждая запись — строка JSON в файле
/// `Library/Application Support/agent-journal.jsonl` контейнера приложения: запрос и куда
/// он ушёл, статусы, обращения к модели с расходом токенов, вызовы инструментов
/// с результатами, итог хода с временем. Читается с симулятора `scripts/agent-journal.sh`.
///
/// Только в отладочной сборке, как `AgentTrace`: в сборке для TestFlight разговор
/// по-прежнему стирается с перезапуском (PRIVACY.md). Файл никуда не отправляется;
/// ключа и заголовков запроса в нём нет.
enum AgentJournal {
    static let fileName = "agent-journal.jsonl"
    private static let previousName = "agent-journal-prev.jsonl"
    /// Файл больше — уходит в «прошлый» при следующем запуске: журнал не растёт без конца.
    private static let sizeLimit = 2_000_000
    /// Длинные тексты (ответ модели, результат инструмента) режутся.
    private static let textLimit = 6_000
    /// Карточек одной карусели в записи об ответе.
    private static let carouselItems = 10

    private static let queue = DispatchQueue(label: "agent-journal", qos: .utility)
    /// Метка запуска приложения: номера ходов начинаются с нуля в каждом.
    private static let session = String(UUID().uuidString.prefix(8))

    /// Ход ленты, к которому относятся записи агента. Ставит `SearchChat` перед ответом.
    @MainActor static var turn: Int?

    static func log(_ kind: String, turn: Int? = nil, _ fields: @autoclosure () -> [String: Any] = [:]) {
        #if DEBUG
        var entry = fields()
        entry["t"] = Date.now.ISO8601Format(.init(includingFractionalSeconds: true, timeZone: .current))
        entry["session"] = session
        entry["kind"] = kind
        if let turn { entry["turn"] = turn }
        guard JSONSerialization.isValidJSONObject(entry),
              let line = try? JSONSerialization.data(withJSONObject: entry, options: [.sortedKeys, .withoutEscapingSlashes])
        else { return }
        queue.async { write(line) }
        #endif
    }

    /// Миллисекунды от начала — для записей о времени.
    static func milliseconds(since start: Date, to end: Date = .now) -> Int {
        Int((end.timeIntervalSince(start) * 1000).rounded())
    }

    static func clip(_ text: String) -> String {
        text.count > textLimit ? String(text.prefix(textLimit)) + "…[обрезано]" : text
    }

    /// Ответ хода словами: что увидел человек.
    static func describe(_ blocks: [AnswerBlock]) -> [[String: Any]] {
        blocks.map { block in
            switch block {
            case .text(let text):
                ["type": "text", "text": text]
            case .heading(let title):
                ["type": "heading", "text": title]
            case .item(let hit):
                ["type": "item", "id": hit.id, "title": hit.title, "subtitle": hit.subtitle]
            case .carousel(_, let title, let hits):
                [
                    "type": "carousel", "title": title, "count": hits.count,
                    "items": hits.prefix(carouselItems).map { "\($0.title) — \($0.subtitle)" },
                ]
            case .tracks(let tracks):
                [
                    "type": "tracks",
                    "items": tracks.map { ["title": "\($0.hit.title) — \($0.hit.subtitle)", "note": $0.note ?? ""] },
                ]
            case .suggestions(let options):
                ["type": "suggestions", "options": options]
            case .notice(let text):
                ["type": "notice", "text": text]
            }
        }
    }

    // MARK: Файл

    private static let url: URL? = {
        guard let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        else { return nil }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(fileName)
        // Разросшийся журнал — в «прошлый», один раз на запуск.
        let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
        if size > sizeLimit {
            let previous = folder.appendingPathComponent(previousName)
            try? FileManager.default.removeItem(at: previous)
            try? FileManager.default.moveItem(at: url, to: previous)
        }
        return url
    }()

    private static func write(_ line: Data) {
        guard let url else { return }
        if !FileManager.default.fileExists(atPath: url.path) {
            FileManager.default.createFile(atPath: url.path, contents: nil)
        }
        guard let handle = try? FileHandle(forWritingTo: url) else { return }
        defer { try? handle.close() }
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: line + Data([0x0A]))
    }
}
