import Foundation

// Поток ответа Messages API (SSE): разбор событий и сборка блоков ответа. Без SwiftUI
// и сети — проверяется `scripts/check-agent-stream.sh`. Формы событий —
// platform.claude.com/docs/en/build-with-claude/streaming.

/// Событие потока, нужное агенту. Незнакомые типы пропускаются: API может их добавлять.
enum ClaudeStreamEvent {
    /// Начало блока ответа: текст, размышление, вызов инструмента и другие
    case blockStart(index: Int, block: [String: Any])
    case textDelta(index: Int, text: String)
    /// Кусок JSON аргументов вызова инструмента
    case inputJSONDelta(index: Int, json: String)
    case thinkingDelta(index: Int, text: String)
    /// Подпись блока размышления — приходит перед концом блока
    case signatureDelta(index: Int, signature: String)
    /// Ссылка на источник у текстового блока (веб-поиск)
    case citationDelta(index: Int, citation: [String: Any])
    case blockStop(index: Int)
    /// Начало ответа: расход токенов на входе (`usage`)
    case messageStart(usage: [String: Any])
    /// Конец ответа: причина остановки и итоговый расход (`usage`)
    case messageDelta(stopReason: String?, usage: [String: Any])
    case messageStop
    /// Ошибка посреди потока (например, `overloaded_error`)
    case error(type: String, message: String)
}

enum ClaudeStreamDecoder {
    /// Событие из строки потока. У каждого события одна строка `data:` с JSON, тип события
    /// продублирован в нём полем `type` — строки `event:` и пустые не нужны.
    static func event(fromLine line: String) -> ClaudeStreamEvent? {
        guard line.hasPrefix("data:") else { return nil }
        let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
        guard let data = payload.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = object["type"] as? String
        else { return nil }
        let index = object["index"] as? Int ?? 0

        switch type {
        case "content_block_start":
            guard let block = object["content_block"] as? [String: Any] else { return nil }
            return .blockStart(index: index, block: block)
        case "content_block_delta":
            guard let delta = object["delta"] as? [String: Any],
                  let kind = delta["type"] as? String
            else { return nil }
            switch kind {
            case "text_delta":
                return (delta["text"] as? String).map { .textDelta(index: index, text: $0) }
            case "input_json_delta":
                return (delta["partial_json"] as? String).map { .inputJSONDelta(index: index, json: $0) }
            case "thinking_delta":
                return (delta["thinking"] as? String).map { .thinkingDelta(index: index, text: $0) }
            case "signature_delta":
                return (delta["signature"] as? String).map { .signatureDelta(index: index, signature: $0) }
            case "citations_delta":
                return (delta["citation"] as? [String: Any]).map { .citationDelta(index: index, citation: $0) }
            default:
                return nil
            }
        case "content_block_stop":
            return .blockStop(index: index)
        case "message_start":
            let message = object["message"] as? [String: Any]
            return .messageStart(usage: message?["usage"] as? [String: Any] ?? [:])
        case "message_delta":
            let delta = object["delta"] as? [String: Any]
            return .messageDelta(
                stopReason: delta?["stop_reason"] as? String,
                usage: object["usage"] as? [String: Any] ?? [:]
            )
        case "message_stop":
            return .messageStop
        case "error":
            let error = object["error"] as? [String: Any]
            return .error(
                type: error?["type"] as? String ?? "error",
                message: error?["message"] as? String ?? ""
            )
        default:
            return nil
        }
    }
}

/// Вызов инструмента из ответа модели.
struct ClaudeToolCall {
    let id: String
    let name: String
    /// Аргументы; `nil` — JSON не разобрался, инструмент запускать нельзя
    let input: [String: Any]?
    /// Сырой текст аргументов — вернуть модели, если он не разобрался
    let rawInput: String
}

/// Собирает ответ модели из событий потока. Блоки хранятся в том виде, в каком пришли:
/// в цикле с инструментами ответ целиком возвращается модели следующим запросом,
/// а блоки размышлений с подписью нельзя ни менять, ни пропускать. То же с серверными
/// инструментами (веб-поиск): их вызов `server_tool_use` и блок результата с зашифрованным
/// содержимым возвращаются как пришли — запускает их сам API, нашего участия не нужно.
struct ClaudeMessageAccumulator {
    private var blocks: [Int: [String: Any]] = [:]
    private var toolInputs: [Int: String] = [:]
    private(set) var stopReason: String?
    /// Расход токенов ответа — для журнала (`AgentJournal`): вход, выход, кэш, число
    /// веб-поисков. Счётчики в потоке накопительные, поздний перекрывает ранний.
    private(set) var usage: [String: Int] = [:]

    mutating func apply(_ event: ClaudeStreamEvent) {
        switch event {
        case .blockStart(let index, let block):
            blocks[index] = block
        case .textDelta(let index, let text):
            append(text, to: "text", at: index)
        case .thinkingDelta(let index, let text):
            append(text, to: "thinking", at: index)
        case .signatureDelta(let index, let signature):
            append(signature, to: "signature", at: index)
        case .inputJSONDelta(let index, let json):
            toolInputs[index, default: ""] += json
        case .citationDelta(let index, let citation):
            guard var block = blocks[index] else { return }
            block["citations"] = (block["citations"] as? [[String: Any]] ?? []) + [citation]
            blocks[index] = block
        case .messageStart(let usage):
            count(usage)
        case .messageDelta(let reason, let usage):
            if let reason { stopReason = reason }
            count(usage)
        case .blockStop, .messageStop, .error:
            break
        }
    }

    /// Числа из `usage`; вложенный счётчик серверных инструментов — теми же ключами.
    private mutating func count(_ fields: [String: Any]) {
        for (key, value) in fields {
            if let nested = value as? [String: Any] {
                count(nested)
            } else if let number = value as? Int {
                usage[key] = number
            }
        }
    }

    private mutating func append(_ piece: String, to key: String, at index: Int) {
        guard var block = blocks[index] else { return }
        block[key] = (block[key] as? String ?? "") + piece
        blocks[index] = block
    }

    /// Блоки ответа по порядку — содержимое сообщения ассистента для следующего запроса.
    var content: [[String: Any]] {
        blocks.keys.sorted().compactMap { index in
            guard var block = blocks[index] else { return nil }
            if Self.callTypes.contains(block["type"] as? String ?? "") {
                // Аргументы возвращаются объектом; не разобрались — пустым, ошибку
                // модель получит в результате инструмента.
                block["input"] = Self.object(from: toolInputs[index] ?? "") ?? [String: Any]()
            }
            return block
        }
    }

    /// Текст ответа — последний текстовый блок: по схеме JSON ответа лежит в нём.
    var answerText: String {
        for index in blocks.keys.sorted().reversed() {
            if let block = blocks[index], block["type"] as? String == "text" {
                return block["text"] as? String ?? ""
            }
        }
        return ""
    }

    /// Блоки с аргументами, которые приходят кусками JSON: наш инструмент и серверный.
    private static let callTypes: Set<String> = ["tool_use", "server_tool_use"]

    /// Запросы серверного веб-поиска в этом ответе — для трассировки.
    var webSearchQueries: [String] {
        blocks.keys.sorted().compactMap { index in
            guard let block = blocks[index], block["type"] as? String == "server_tool_use" else { return nil }
            return Self.object(from: toolInputs[index] ?? "")?["query"] as? String ?? ""
        }
    }

    /// Серверный инструмент вызван, а результата в этом ответе нет: модель позвала его
    /// вместе с нашим, и API запустит его со следующим запросом, после наших результатов.
    var hasPendingServerTool: Bool {
        let answered = Set(blocks.values.compactMap { $0["tool_use_id"] as? String })
        return blocks.values.contains { block in
            block["type"] as? String == "server_tool_use" && !answered.contains(block["id"] as? String ?? "")
        }
    }

    /// Вызовы наших инструментов. Серверные сюда не входят: их запускает API.
    var toolCalls: [ClaudeToolCall] {
        blocks.keys.sorted().compactMap { index in
            guard let block = blocks[index], block["type"] as? String == "tool_use",
                  let id = block["id"] as? String, let name = block["name"] as? String
            else { return nil }
            let raw = toolInputs[index] ?? ""
            return ClaudeToolCall(id: id, name: name, input: Self.object(from: raw), rawInput: raw)
        }
    }

    /// Аргументы вызова: пустая строка — вызов без аргументов.
    private static func object(from json: String) -> [String: Any]? {
        let trimmed = json.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return [:] }
        guard let data = trimmed.data(using: .utf8) else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }
}
