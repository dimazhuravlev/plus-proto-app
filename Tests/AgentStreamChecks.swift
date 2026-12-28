import Foundation

@main enum AgentStreamChecks {
    static func main() {
        answerParser()
        streamAccumulator()
        orderedJSON()
        schema()
        print("PASS: agent answer parser, stream accumulator, ordered JSON and answer schema")
    }

    // MARK: Разбор ответа

    /// Ответ в порядке схемы: содержимое блока, `type` — последним; у трека `note` перед `id`.
    private static let full = """
    {"blocks":[{"text":"«De-Loused» — дебютный альбом.","type":"text"},{"id":"album-1","type":"item"},\
    {"heading":"С чего начать","type":"heading"},\
    {"items":[{"note":"Первая вещь.","id":"track-1"},{"note":null,"id":"track-2"}],"type":"tracks"},\
    {"title":"Похожее","ids":["album-2","album-3"],"type":"carousel"},\
    {"options":["А второй альбом?"],"type":"suggestions"},{"notice":"Только про музыку.","type":"notice"},\
    {"payload":1,"type":"future"}]}
    """

    private static func answerParser() {
        let all = AnswerStreamParser.blocks(from: full)
        precondition(all == [
            .text("«De-Loused» — дебютный альбом."),
            .item(id: "album-1"),
            .heading("С чего начать"),
            .tracks([.init(id: "track-1", note: "Первая вещь."), .init(id: "track-2", note: nil)]),
            .carousel(title: "Похожее", ids: ["album-2", "album-3"]),
            .suggestions(["А второй альбом?"]),
            .notice("Только про музыку."),
        ], "full answer: \(all)")

        // Любой обрыв: разбор не падает, блоков не больше, чем в полном ответе, и каждый
        // законченный блок уже не меняется.
        let characters = Array(full)
        var previous: [AnswerWire] = []
        for end in 0...characters.count {
            let partial = AnswerStreamParser.blocks(from: String(characters[..<end]))
            precondition(partial.count <= all.count, "cut at \(end)")
            // Всё, кроме последнего показанного блока, совпадает с полным ответом.
            for (index, block) in partial.dropLast().enumerated() {
                precondition(block == all[index], "cut at \(end): block \(index) changed")
            }
            // Лента только растёт: блоки не пропадают — и абзац тоже, пока дописывается
            // его `type`.
            precondition(partial.count >= previous.count, "cut at \(end): shrank")
            previous = partial
        }

        // Абзац печатается по мере прихода.
        let typing = AnswerStreamParser.blocks(from: #"{"blocks":[{"type":"text","text":"Привет, ми"#)
        precondition(typing == [.text("Привет, ми")], "typing: \(typing)")
        // Лента просит только законченные блоки: недописанный абзац ждёт.
        precondition(AnswerStreamParser.blocks(from: #"{"blocks":[{"text":"Привет, ми"#, finishedOnly: true).isEmpty)
        let done = AnswerStreamParser.blocks(
            from: #"{"blocks":[{"text":"Готов","type":"text"},{"text":"Ещё пи"#,
            finishedOnly: true
        )
        precondition(done == [.text("Готов")], "finished only: \(done)")
        // Тип ещё не пришёл, текст уже идёт.
        let untyped = AnswerStreamParser.blocks(from: #"{"blocks":[{"text":"Сначала текст"#)
        precondition(untyped == [.text("Сначала текст")], "untyped: \(untyped)")
        // Тип дописывается — абзац остаётся на месте.
        let typing2 = AnswerStreamParser.blocks(from: #"{"blocks":[{"text":"Сначала текст","type":"te"#)
        precondition(typing2 == [.text("Сначала текст")], "type tail: \(typing2)")
        // Порядок ключей разбору не важен: `type` первым читается так же.
        let typeFirst = AnswerStreamParser.blocks(from: #"{"blocks":[{"type":"item","id":"album-1"}]}"#)
        precondition(typeFirst == [.item(id: "album-1")], "type first: \(typeFirst)")
        // Обрыв посреди экранирования.
        precondition(AnswerStreamParser.blocks(from: #"{"blocks":[{"type":"text","text":"а\"#) == [.text("а")])
        precondition(AnswerStreamParser.blocks(from: #"{"blocks":[{"type":"text","text":"а\u04"#) == [.text("а")])
        precondition(AnswerStreamParser.blocks(from: #"{"blocks":[{"type":"text","text":"а\\"#) == [.text("а\\")])
        // Карточки ждут конца блока: недописанная карусель не показывается.
        let waiting = AnswerStreamParser.blocks(from: #"{"blocks":[{"type":"text","text":"Вот"},{"type":"carousel","title":"Кино","ids":["movie-1","#)
        precondition(waiting == [.text("Вот")], "waiting: \(waiting)")
        // Мусор и пустота.
        precondition(AnswerStreamParser.blocks(from: "").isEmpty)
        precondition(AnswerStreamParser.blocks(from: "не json").isEmpty)
        precondition(AnswerStreamParser.blocks(from: #"{"blocks":[{"type":"text","text":""}]}"#).isEmpty)
    }

    // MARK: Поток

    private static func streamAccumulator() {
        let lines = [
            #"event: message_start"#,
            #"data: {"type":"message_start","message":{"id":"msg_1","content":[],"usage":{"input_tokens":120,"cache_read_input_tokens":900,"output_tokens":1}}}"#,
            #"data: {"type":"content_block_start","index":0,"content_block":{"type":"thinking","thinking":"","signature":""}}"#,
            #"data: {"type":"content_block_delta","index":0,"delta":{"type":"thinking_delta","thinking":""}}"#,
            #"data: {"type":"content_block_delta","index":0,"delta":{"type":"signature_delta","signature":"EqQB"}}"#,
            #"data: {"type":"content_block_stop","index":0}"#,
            #"data: {"type":"content_block_start","index":1,"content_block":{"type":"tool_use","id":"toolu_1","name":"search_catalog","input":{}}}"#,
            #"data: {"type":"content_block_delta","index":1,"delta":{"type":"input_json_delta","partial_json":"{\"query\": \"Mars"}}"#,
            #"data: {"type":"content_block_delta","index":1,"delta":{"type":"input_json_delta","partial_json":" Volta\", \"domain\": \"music\"}"}}"#,
            #"data: {"type":"content_block_stop","index":1}"#,
            #"data: {"type":"ping"}"#,
            #"data: {"type":"brand_new_event","index":7}"#,
            #"data: {"type":"message_delta","delta":{"stop_reason":"tool_use"},"usage":{"output_tokens":40,"server_tool_use":{"web_search_requests":1}}}"#,
            #"data: {"type":"message_stop"}"#,
        ]
        var message = ClaudeMessageAccumulator()
        for line in lines {
            if let event = ClaudeStreamDecoder.event(fromLine: line) { message.apply(event) }
        }
        precondition(message.stopReason == "tool_use")
        // Расход токенов для журнала: поздний счётчик перекрывает ранний, вложенный — тем же ключом.
        precondition(
            message.usage == ["input_tokens": 120, "cache_read_input_tokens": 900, "output_tokens": 40, "web_search_requests": 1],
            "usage: \(message.usage)"
        )
        let content = message.content
        precondition(content.count == 2)
        // Размышление возвращается как пришло: с подписью.
        precondition(content[0]["type"] as? String == "thinking")
        precondition(content[0]["signature"] as? String == "EqQB")
        precondition(content[0]["thinking"] as? String == "")
        // Аргументы вызова собраны в объект.
        let input = content[1]["input"] as? [String: Any]
        precondition(input?["query"] as? String == "Mars Volta" && input?["domain"] as? String == "music")
        let calls = message.toolCalls
        precondition(calls.count == 1 && calls[0].id == "toolu_1" && calls[0].name == "search_catalog")
        precondition(calls[0].input?["query"] as? String == "Mars Volta")

        // Текст ответа — последний текстовый блок; оборванные аргументы инструмента не разбираются.
        var answer = ClaudeMessageAccumulator()
        for line in [
            #"data: {"type":"content_block_start","index":0,"content_block":{"type":"text","text":""}}"#,
            #"data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"{\"blocks\":["}}"#,
            #"data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"]}"}}"#,
            #"data: {"type":"content_block_start","index":1,"content_block":{"type":"tool_use","id":"toolu_2","name":"get_album_tracks","input":{}}}"#,
            #"data: {"type":"content_block_delta","index":1,"delta":{"type":"input_json_delta","partial_json":"{\"album_id\": \"alb"}}"#,
            #"data: {"type":"message_delta","delta":{"stop_reason":"max_tokens"}}"#,
        ] {
            if let event = ClaudeStreamDecoder.event(fromLine: line) { answer.apply(event) }
        }
        precondition(answer.answerText == #"{"blocks":[]}"#)
        precondition(answer.toolCalls.first?.input == nil)
        precondition(answer.stopReason == "max_tokens")

        // Веб-поиск: серверный вызов и его результат возвращаются как пришли, нашим
        // инструментом он не считается; ответ — последний текстовый блок.
        var web = ClaudeMessageAccumulator()
        for line in [
            #"data: {"type":"content_block_start","index":0,"content_block":{"type":"text","text":""}}"#,
            #"data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Проверю."}}"#,
            #"data: {"type":"content_block_start","index":1,"content_block":{"type":"server_tool_use","id":"srvtoolu_1","name":"web_search","input":{}}}"#,
            #"data: {"type":"content_block_delta","index":1,"delta":{"type":"input_json_delta","partial_json":"{\"query\":\"mars volta"}}"#,
            #"data: {"type":"content_block_delta","index":1,"delta":{"type":"input_json_delta","partial_json":" 2026\"}"}}"#,
            #"data: {"type":"content_block_start","index":2,"content_block":{"type":"web_search_tool_result","tool_use_id":"srvtoolu_1","content":[{"type":"web_search_result","url":"https://example.com","title":"T","encrypted_content":"Eq=="}]}}"#,
            #"data: {"type":"content_block_start","index":3,"content_block":{"type":"text","text":""}}"#,
            #"data: {"type":"content_block_delta","index":3,"delta":{"type":"text_delta","text":"{\"blocks\":[]}"}}"#,
            #"data: {"type":"content_block_delta","index":3,"delta":{"type":"citations_delta","citation":{"type":"web_search_result_location","url":"https://example.com"}}}"#,
            #"data: {"type":"message_delta","delta":{"stop_reason":"pause_turn"}}"#,
        ] {
            if let event = ClaudeStreamDecoder.event(fromLine: line) { web.apply(event) }
        }
        precondition(web.stopReason == "pause_turn")
        precondition(web.toolCalls.isEmpty, "server tool is not ours to run")
        precondition(!web.hasPendingServerTool, "the search already has its result")
        var deferred = ClaudeMessageAccumulator()
        for line in [
            #"data: {"type":"content_block_start","index":0,"content_block":{"type":"server_tool_use","id":"srvtoolu_2","name":"web_search","input":{}}}"#,
            #"data: {"type":"content_block_start","index":1,"content_block":{"type":"tool_use","id":"toolu_9","name":"search_catalog","input":{}}}"#,
            #"data: {"type":"message_delta","delta":{"stop_reason":"tool_use"}}"#,
        ] {
            if let event = ClaudeStreamDecoder.event(fromLine: line) { deferred.apply(event) }
        }
        precondition(deferred.hasPendingServerTool, "search waits for our tool results")
        precondition(web.webSearchQueries == ["mars volta 2026"])
        precondition(web.answerText == #"{"blocks":[]}"#)
        let replay = web.content
        precondition(replay.count == 4)
        precondition((replay[1]["input"] as? [String: Any])?["query"] as? String == "mars volta 2026")
        let results = replay[2]["content"] as? [[String: Any]]
        precondition(results?.first?["encrypted_content"] as? String == "Eq==")
        precondition((replay[3]["citations"] as? [[String: Any]])?.count == 1)

        if case .error(let type, _)? = ClaudeStreamDecoder.event(
            fromLine: #"data: {"type": "error", "error": {"type": "overloaded_error", "message": "Overloaded"}}"#
        ) {
            precondition(type == "overloaded_error")
        } else {
            preconditionFailure("error event")
        }
    }

    // MARK: JSON с порядком ключей

    private static func orderedJSON() {
        let value: OrderedJSON = [
            "я": "в «кавычках» \"и\" с / косой",
            "b": [true, nil, "x"],
            "a": .plain(["z": 1, "y": [2, 3]] as [String: Any]),
            "n": .plain(16_000),
        ]
        // Свои ключи — в порядке записи, готовые значения — по алфавиту.
        precondition(
            value.text == #"{"я":"в «кавычках» \"и\" с / косой","b":[true,null,"x"],"a":{"y":[2,3],"z":1},"n":16000}"#,
            value.text
        )
        // То, что не JSON, не роняет сборку запроса.
        precondition(OrderedJSON.plain(Date()).text == "null")
        precondition((try? JSONSerialization.jsonObject(with: value.data)) != nil)
    }

    // MARK: Схема

    /// Схема ответа — валидный JSON с правилами строгого режима: у каждого объекта
    /// перечислены все ключи и запрещены лишние. Порядок ключей задан: у блока `type`
    /// последний, у трека `note` перед `id` (см. `AnswerSchema`).
    private static func schema() {
        let text = AnswerSchema.jsonSchema.text
        guard let schema = try? JSONSerialization.jsonObject(with: Data(text.utf8)) else {
            preconditionFailure("schema is not JSON: \(text)")
        }
        func check(_ node: Any) {
            if let object = node as? [String: Any] {
                if object["type"] as? String == "object" {
                    let properties = object["properties"] as? [String: Any] ?? [:]
                    let required = Set(object["required"] as? [String] ?? [])
                    precondition(required == Set(properties.keys), "required: \(properties.keys)")
                    precondition(object["additionalProperties"] as? Bool == false)
                }
                object.values.forEach(check)
            } else if let list = node as? [Any] {
                list.forEach(check)
            }
        }
        check(schema)

        let string = #"{"type":"string"}"#
        func block(_ type: String, _ content: String) -> String {
            #"{"type":"object","properties":{"# + content + #","type":{"type":"string","const":""# + type
                + #""}},"required":["#
        }
        for expected in [
            block("text", #""text":"# + string),
            block("heading", #""heading":"# + string),
            block("item", #""id":"# + string),
            block("carousel", #""title":"# + string + #","ids":{"type":"array","items":"# + string + "}"),
            block("suggestions", #""options":{"type":"array","items":"# + string + "}"),
            block("notice", #""notice":"# + string),
            #""properties":{"note":{"type":["string","null"]},"id":{"type":"string"}},"required":["note","id"]"#,
            #""required":["title","ids","type"]"#,
            #""required":["items","type"]"#,
        ] {
            precondition(text.contains(expected), "schema order: \(expected)")
        }
    }
}
