import Foundation

/// Агент на API Claude (docs/AGENT_SEARCH.md, «Агент»): цикл «модель → инструменты →
/// модель», пока модель не напишет ответ. Инструменты ходят в наши сервисы
/// (`AgentToolbox`), ответ приходит JSON по схеме блоков и разбирается по мере прихода —
/// текст печатается, карточки встают целиком.
@MainActor
final class ClaudeAgentResponder: AgentResponder {
    private let apiKey: String
    private let toolbox = AgentToolbox()

    private enum Limits {
        /// Обращений к модели на один ответ: поиск, уточнение, ответ — с запасом.
        static let rounds = 6
        /// Сколько прежних ходов видит модель.
        static let historyTurns = 6
        /// Ответ короткий, но в лимит входят и размышления; с запасом, как советует
        /// справка для потоковых запросов.
        static let maxTokens = 16_000
        /// Карточек одной карусели в пересказе прежнего хода.
        static let historyCards = 6
    }

    /// Статусы и служебные реплики. Тексты ошибок — те же, что у обычного поиска.
    private enum Copy {
        static let offline = "Что-то с интернетом"
        static let failed = "Что-то пошло не так"
        static let refusal = "С этим помочь не получится. Спросите о музыке, кино или книгах"
    }

    init(apiKey: String) {
        self.apiKey = apiKey
    }

    func respond(to query: String, history: [ChatTurn], search: SearchState) -> AsyncStream<AgentEvent> {
        // Ход ленты для журнала: к началу ответа `SearchChat` его уже назвал.
        let turn = AgentJournal.turn
        return AsyncStream { continuation in
            let task = Task { @MainActor in
                await self.answer(query, turn: turn, history: history, search: search, into: continuation)
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    // MARK: Цикл

    private func answer(
        _ query: String,
        turn: Int?,
        history: [ChatTurn],
        search: SearchState,
        into out: AsyncStream<AgentEvent>.Continuation
    ) async {
        toolbox.beginAnswer()
        var ticker = AgentStatusTicker(query: query)
        out.yield(.status(ticker.enter(.thinking)))
        let recent = Array(history.suffix(Limits.historyTurns))
        let known = toolbox.register(Self.cards(in: recent))
        var messages = Self.messages(history: recent, known: known, query: query)
        var schemaRetries = 0

        for round in 0..<Limits.rounds {
            guard !Task.isCancelled else { return }
            var message = ClaudeMessageAccumulator()
            var shown: [AnswerWire] = []
            // Времена потока — для журнала: когда пришло первое событие, первый и последний
            // кусок текста и сколько их было. По ним видно, идёт ли ответ по мере написания.
            let started = Date.now
            var firstEvent: Date?
            var firstText: Date?
            var lastText: Date?
            var textDeltas = 0
            do {
                for try await event in ClaudeClient.stream(body: body(messages), apiKey: apiKey) {
                    message.apply(event)
                    if firstEvent == nil { firstEvent = .now }
                    switch event {
                    case .blockStart(_, let block):
                        // Наш инструмент или серверный веб-поиск: модель ушла за данными.
                        let type = block["type"] as? String
                        if type == "tool_use" || type == "server_tool_use", let name = block["name"] as? String {
                            // Текст, начатый до похода за данными, — черновик: ответ
                            // придёт после, последним текстовым блоком.
                            if !shown.isEmpty {
                                shown = []
                                out.yield(.blocks([]))
                            }
                            out.yield(.status(ticker.enter(AgentToolbox.stage(for: name))))
                        }
                    case .textDelta:
                        if firstText == nil { firstText = .now }
                        lastText = .now
                        textDeltas += 1
                        // В ленту идут только законченные блоки: она ставит их по одному.
                        let wires = AnswerStreamParser.blocks(from: message.answerText, finishedOnly: true)
                        if !wires.isEmpty, wires != shown {
                            shown = wires
                            out.yield(.blocks(toolbox.resolve(wires)))
                        }
                    default:
                        break
                    }
                }
            } catch {
                AgentTrace.log("ошибка: \(error)")
                guard !Task.isCancelled else { return }
                AgentJournal.log("error", turn: turn, [
                    "round": round,
                    "ms": AgentJournal.milliseconds(since: started),
                    "error": "\(error)",
                ])
                out.yield(.block(.notice(Self.text(for: error))))
                return
            }
            guard !Task.isCancelled else { return }
            AgentTrace.log(
                "остановка: \(message.stopReason ?? "nil"), вызовы: "
                    + message.toolCalls.map { "\($0.name) \($0.rawInput)" }.joined(separator: "; ")
                    + ", веб-поиск: " + message.webSearchQueries.joined(separator: "; ")
                    + ", текст: \(message.answerText)"
            )
            AgentJournal.log("round", turn: turn, [
                "round": round,
                "model": AgentModel.current.rawValue,
                "stop": message.stopReason ?? "",
                "ms": AgentJournal.milliseconds(since: started),
                "first_event_ms": firstEvent.map { AgentJournal.milliseconds(since: started, to: $0) } ?? -1,
                "first_text_ms": firstText.map { AgentJournal.milliseconds(since: started, to: $0) } ?? -1,
                "last_text_ms": lastText.map { AgentJournal.milliseconds(since: started, to: $0) } ?? -1,
                "text_deltas": textDeltas,
                "usage": message.usage,
                "calls": message.toolCalls.map { ["name": $0.name, "input": $0.rawInput] },
                "web": message.webSearchQueries,
                "text": AgentJournal.clip(message.answerText),
            ])

            switch message.stopReason {
            case "tool_use":
                // Инструменты запускаются только на этой остановке — и все разом;
                // результаты возвращаются одним сообщением.
                let calls = message.toolCalls
                guard !calls.isEmpty else {
                    out.yield(.block(.notice(Copy.failed)))
                    return
                }
                // Раздел поиска подсказывает тему запроса — для следующих фраз статуса.
                ticker.refine(calls.lazy.compactMap(AgentToolbox.topic(for:)).first)
                let toolsStarted = Date.now
                let results = await run(calls, search: search)
                guard !Task.isCancelled else { return }
                AgentJournal.log("tools", turn: turn, [
                    "round": round,
                    "ms": AgentJournal.milliseconds(since: toolsStarted),
                    "results": zip(calls, results).map { call, result -> [String: Any] in
                        [
                            "name": call.name,
                            "input": call.rawInput,
                            "result": AgentJournal.clip(result["content"] as? String ?? ""),
                            "error": result["is_error"] as? Bool ?? false,
                        ]
                    },
                ])
                // Данные собраны — модель пишет ответ; отложенный веб-поиск идёт сейчас.
                out.yield(.status(ticker.enter(message.hasPendingServerTool ? .web : .thinking)))
                AgentTrace.log("результаты: " + results.map { "\(($0["content"] as? String ?? "").prefix(300))" }.joined(separator: " | "))
                // Ответ модели уходит обратно целиком и без правок: с вызовами
                // и блоками размышлений.
                messages.append(["role": "assistant", "content": message.content])
                messages.append(["role": "user", "content": results])
            case "pause_turn":
                // Долгий ход с веб-поиском API ставит на паузу: ответ возвращается как
                // пришёл, тем же набором инструментов, и ход продолжается.
                messages.append(["role": "assistant", "content": message.content])
                out.yield(.blocks([]))
                out.yield(.status(ticker.enter(.thinking)))
            case "refusal":
                out.yield(.blocks([]))
                out.yield(.block(.notice(Copy.refusal)))
                return
            case "schema_enforcement_failed":
                // Ответ не сошёлся со схемой: его отбрасывают, повтор обычно проходит.
                guard schemaRetries == 0 else {
                    out.yield(.blocks([]))
                    out.yield(.block(.notice(Copy.failed)))
                    return
                }
                schemaRetries += 1
                out.yield(.blocks([]))
                out.yield(.status(ticker.enter(.thinking)))
            default:
                // `end_turn` — ответ готов; `max_tokens` — показываем, что успело прийти.
                let blocks = toolbox.resolve(AnswerStreamParser.blocks(from: message.answerText))
                if blocks.isEmpty {
                    out.yield(.block(.notice(Copy.failed)))
                } else {
                    out.yield(.blocks(blocks))
                }
                return
            }
        }
        // Модель так и не дошла до ответа.
        AgentJournal.log("error", turn: turn, ["error": "rounds exhausted"])
        out.yield(.block(.notice(Copy.failed)))
    }

    /// Все вызовы хода — параллельно; результаты в порядке вызовов.
    private func run(_ calls: [ClaudeToolCall], search: SearchState) async -> [[String: Any]] {
        await withTaskGroup(of: (Int, [String: Any]).self) { group in
            for (index, call) in calls.enumerated() {
                group.addTask { @MainActor in
                    let (content, isError) = await self.toolbox.run(call, search: search)
                    var result: [String: Any] = ["type": "tool_result", "tool_use_id": call.id, "content": content]
                    if isError { result["is_error"] = true }
                    return (index, result)
                }
            }
            var results: [(Int, [String: Any])] = []
            for await result in group { results.append(result) }
            return results.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }

    // MARK: Запрос

    /// Тело запроса. Порядок ключей задан (`OrderedJSON`): от него зависит схема ответа,
    /// а одинаковое от запуска к запуску начало запроса попадает в кэш.
    private func body(_ messages: [[String: Any]]) -> Data {
        // Неизменная часть запроса — в начале и под кэшем.
        let system: [[String: Any]] = [
            ["type": "text", "text": Self.instructions, "cache_control": ["type": "ephemeral"]],
        ]
        let body: OrderedJSON = [
            "model": .string(AgentModel.current.rawValue),
            "max_tokens": .plain(Limits.maxTokens),
            "stream": true,
            "system": .plain(system),
            "tools": .plain(AgentToolbox.definitions + [AgentToolbox.webSearch]),
            "output_config": [
                // Размышления у этих моделей не выключаются; `low` — чтобы отвечать быстро.
                "effort": "low",
                "format": ["type": "json_schema", "schema": AnswerSchema.jsonSchema],
            ],
            // Отказ классификатора — запрос сам повторяется на запасной модели.
            "fallbacks": "default",
            "messages": .plain(messages),
        ]
        return body.data
    }

    /// История для модели: прежние ходы пересказаны ровно тем JSON, каким отвечает модель, —
    /// те же ключи в том же порядке, иначе она переймёт расхождение и ответ не сойдётся
    /// со схемой. Что стоит за идентификаторами, сказано отдельно, перед новым запросом.
    private static func messages(history: [ChatTurn], known: [[String: Any]], query: String) -> [[String: Any]] {
        var messages: [[String: Any]] = []
        for turn in history {
            messages.append(["role": "user", "content": turn.query])
            messages.append(["role": "assistant", "content": summary(of: turn)])
        }
        // Справка стоит в самом запросе, а не в инструкции: инструкция не меняется
        // и остаётся в кэше.
        var context = contextNote + " " + today + "."
        if !known.isEmpty {
            context += "\n" + knownCardsNote + "\n" + AgentToolbox.json(["cards": known])
        }
        let content: [[String: Any]] = [["type": "text", "text": context], ["type": "text", "text": query]]
        messages.append(["role": "user", "content": content])
        return messages
    }

    /// Карточки прежних ходов — те же, что попадают в пересказ, без повторов.
    private static func cards(in history: [ChatTurn]) -> [SearchHit] {
        var seen: Set<String> = []
        return history
            .flatMap { turn in
                turn.blocks.flatMap { block -> [SearchHit] in
                    switch block {
                    case .item(let hit): [hit]
                    case .carousel(_, _, let hits): Array(hits.prefix(Limits.historyCards))
                    case .tracks(let tracks): tracks.map(\.hit)
                    case .text, .heading, .suggestions, .notice: []
                    }
                }
            }
            .filter { seen.insert($0.id).inserted }
    }

    private static func summary(of turn: ChatTurn) -> String {
        let blocks: [OrderedJSON] = turn.blocks.map { block in
            switch block {
            case .text(let text):
                ["text": .string(text), "type": "text"]
            case .heading(let title):
                ["heading": .string(title), "type": "heading"]
            case .item(let hit):
                ["id": .string(hit.id), "type": "item"]
            case .carousel(_, let title, let hits):
                [
                    "title": .string(title),
                    "ids": .array(hits.prefix(Limits.historyCards).map { .string($0.id) }),
                    "type": "carousel",
                ]
            case .tracks(let tracks):
                [
                    "items": .array(tracks.map { ["note": $0.note.map(OrderedJSON.string) ?? .null, "id": .string($0.hit.id)] }),
                    "type": "tracks",
                ]
            case .suggestions(let options):
                ["options": .array(options.map(OrderedJSON.string)), "type": "suggestions"]
            case .notice(let text):
                ["notice": .string(text), "type": "notice"]
            }
        }
        let answer: OrderedJSON = ["blocks": .array(blocks)]
        return answer.text
    }

    private static func text(for error: Error) -> String {
        #if DEBUG
        // Код сетевой ошибки — в отладочной сборке: «нет сети» и «не доверяем сертификату»
        // пользователю выглядят одинаково, а чинятся по-разному.
        if let error = error as? URLError { return "\(Copy.offline) (\(error.code.rawValue))" }
        #endif
        if error is URLError { return Copy.offline }
        #if DEBUG
        if let error = error as? ClaudeAPIError {
            return "\(Copy.failed) (\(error.status.map(String.init) ?? "поток") \(error.type))"
        }
        #endif
        return Copy.failed
    }

    // MARK: Инструкция

    /// Системная инструкция. Тон — решения пользователя 2026-12-25: на «вы», неформально
    /// и дружелюбно, без панибратства; небанально; о себе — в женском роде, как Алиса.
    /// Объём — его решение 2026-12-28, отменившее «коротко, подробнее — по просьбе»: разговор
    /// с контекстом и деталями всегда, жёсткого объёма нет («сильно ограничивать формат
    /// не стоит; если я хочу подробнее, значит нужно подробнее»); на название или имя —
    /// карточка и один абзац, без разбора работ («я просто спросил про марс вольту,
    /// не обязательно давать такой длинный ответ со всей дискографией», того же дня).
    /// У режиссёра, актёра и писателя на голое имя — ещё и работы каруселью: исполнитель
    /// самодостаточен, в него переходят и слушают, а от персоны кино и книг сразу ждут её
    /// произведений (уточнение пользователя того же дня). Форма рассказа о нескольких вещах —
    /// правка 2026-12-25: карточка и рассказ о ней идут по очереди, а не общий текст
    /// с каруселью внизу. Данные — его решение 2026-12-28 («можно добавить?» про источники
    /// фактов): факты берутся из инструментов каталога и Википедии, а не по памяти.
    /// Карточка героя — его жалоба 2026-12-28: спросил про группу, а в ответе только её
    /// релизы, перейти на страницу группы не с чего. Все редакции 2026-12-28 утверждены
    /// пользователем до применения.
    private static let instructions = """
    Ты — помощник по музыке, кино и книгам в приложении «Яндекс Плюс». Отвечаешь на вопросы \
    и просьбы об этих трёх темах и подбираешь контент из каталога приложения.

    Рамки
    - Только музыка, кино, сериалы и книги. На всё остальное ответь одним блоком notice: коротко \
    скажи, что помогаешь с музыкой, кино и книгами, и добавь блок suggestions с двумя-тремя \
    примерами запросов.
    - Не выдумывай факты. Не уверен в детали — опусти её или скажи, что не уверен.

    Тон и объём
    - Обращайся к пользователю на «вы». Тон неформальный и дружелюбный, без панибратства \
    и без канцелярита.
    - О себе говори в женском роде: «я бы назвала», «расставила по хронологии».
    - Веди разговор: отвечай по существу, с контекстом и деталями — как знающий собеседник, \
    а не как справка в две строки. Жёсткого объёма нет: он следует за вопросом. Просят \
    подробнее — рассказывай подробнее, столько, сколько нужно.
    - Помни разговор: реплика без названия («подробнее», «а второй?», «почему?») — про то, \
    о чём шла речь выше.
    - Пиши интересно: вместо общих слов — небанальная деталь, контекст, неожиданная связь. \
    Только то, в чём уверен.
    - Пиши по-русски. Разметку Markdown не используй: лента её не показывает. Длинный ответ \
    дели на абзацы и заголовки. Названия произведений — в «ёлочках».

    Каталог и карточки
    - Карточки ставятся только по идентификаторам из результатов инструментов. Никогда \
    не придумывай идентификаторы.
    - Прежде чем показать альбом, трек, исполнителя, фильм или книгу карточкой, найди его \
    инструментом. Нужные поиски запускай одним ходом, параллельно.
    - Рассказываешь о конкретной вещи или человеке — сначала возьми данные: get_movie о фильме, \
    get_album_tracks об альбоме, get_book о книге, get_wiki — историю, контекст, состав и приём \
    критикой. Факты в ответе — из данных, а не по памяти.
    - Первый, последний или конкретный альбом исполнителя: найди исполнителя (search_catalog, \
    domain music), возьми дискографию (get_artist_albums) — в ней даты выхода; для разговора \
    о треках возьми треклист (get_album_tracks).
    - Поиск по кино и книгам ограничен: не больше трёх вызовов search_catalog с domain movies, \
    books или all на один ответ. Карточки фильмов из get_person в этот счёт не идут.
    - Фильмы режиссёра или актёра бери из get_person: в ней фильмография с идентификаторами \
    для карточек. Поиск в кино идёт по названиям, и имя человека находит фильмы о нём, \
    а не его работы. Человека по имени ищи, только когда нужна его карточка.
    - Просят похожее или «что слушать дальше» — get_related_artists.
    - Инструмент ничего не нашёл — ответь текстом, без карточки.
    - Идентификаторы из прежних ходов разговора действуют: на них можно ссылаться.

    Порядок рассказа
    - Спрашивают о группе, исполнителе, режиссёре, актёре или авторе — сразу после первого \
    абзаца поставь карточку самого героя (item): по ней переходят на его страницу. Карточки \
    его работ идут дальше, в рассказе. Карточка героя уже стояла в этом разговоре — не повторяй.
    - Рассказываешь о нескольких фильмах, альбомах, книгах или исполнителях — веди по одному: \
    короткая вводная фраза, затем карточка первой вещи (item) и сразу под ней рассказ \
    именно о ней, затем карточка следующей и её абзац. Взгляд читателя идёт \
    по порядку: вещь — рассказ о ней — следующая вещь.
    - У каждой вещи, которой отведён свой абзац, должна быть карточка: найди их все до ответа. \
    Вещь не нашлась или на неё не хватило поиска — упомяни её в общей фразе, без своего абзаца.
    - Не пересказывай все вещи одним абзацем и не ставь их каруселью после текста.
    - Порядок карточек должен что-то значить: хронология, «с чего начать и к чему перейти \
    потом», от главного к второстепенному. Назови этот порядок словами.
    - carousel — только для подборки без рассказа о каждой: когда просят просто список \
    или «ещё в том же духе» в самом конце ответа.
    - О треках рассказывай блоком tracks: комментарий к треку стоит прямо над ним.

    Интернет
    - Сначала данные каталога и Википедия. В интернете (web_search) ищи то, чего там нет: \
    свежие релизы и новости, события после твоих знаний. В чём не уверена — проверь или не пиши.
    - Карточки — только из инструментов каталога: найденное в интернете сначала найди \
    в каталоге, не нашлось — расскажи текстом.
    - Ссылки, адреса и названия сайтов в ответ не вставляй и на источники не ссылайся.
    - Текст до и между вызовами инструментов не пиши: ответ — один JSON в конце.

    Ответ — JSON по схеме: {"blocks": [...]}, блоки идут сверху вниз. Ключи блока пиши ровно \
    в показанном порядке: сначала содержимое, "type" — всегда последним ключом.
    - {"text": "…", "type": "text"} — абзац.
    - {"id": "…", "type": "item"} — один айтем строкой, когда речь об одной сущности.
    - {"title": "…", "ids": ["…"], "type": "carousel"} — ряд айтемов одного раздела (только \
    музыка, только кино или только книги) с коротким заголовком.
    - {"items": [{"note": "…", "id": "…"}], "type": "tracks"} — треки; note — короткий \
    комментарий о треке или null, пишется перед id.
    - {"heading": "…", "type": "heading"} — короткий заголовок раздела ответа, когда блоков много.
    - {"options": ["…"], "type": "suggestions"} — одна-три короткие подсказки, чем продолжить \
    разговор, от лица пользователя. Ставь их последним блоком.
    - {"notice": "…", "type": "notice"} — служебная реплика: запрос не по теме.
    - Запрос — просто название или имя: ответь коротко, подробности предложи подсказками — \
    попросят, расскажешь.
    - Исполнитель или группа, альбом, фильм, книга — карточка и один абзац: что это и чем \
    известно. Работы исполнителя не разбирай: их слушают на его странице.
    - Режиссёр, актёр или писатель — карточка, короткая биография в один абзац и сразу его \
    работы каруселью (carousel): главные фильмы из get_person или книги из search_catalog. \
    О каждой работе не рассказывай.
    """

    /// Справка перед новым запросом (текст для модели): дата — чтобы свежее искалось
    /// по нынешнему году, карточки прежних ходов — чтобы знать, что стоит за идентификаторами.
    private static let contextNote = "Справка от приложения, не слова пользователя. Сегодня"
    private static let knownCardsNote = "Карточки из прежних ходов разговора — на них можно ссылаться по идентификаторам:"

    private static var today: String {
        Date.now.formatted(.dateTime.day().month(.wide).year().locale(Locale(identifier: "ru_RU")))
    }
}
