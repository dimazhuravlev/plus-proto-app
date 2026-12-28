import Foundation

// Формат ответа агента — JSON по схеме (`AnswerSchema`) — и его разбор по мере прихода.
// Без SwiftUI и моделей приложения — проверяется `scripts/check-agent-stream.sh`.

/// Блок ответа в том виде, в каком его пишет модель: карточки названы идентификаторами.
/// В блоки ленты (`AnswerBlock`) их превращает реестр карточек (`AgentToolbox.resolve`).
enum AnswerWire: Equatable {
    case text(String)
    case heading(String)
    case item(id: String)
    case carousel(title: String, ids: [String])
    case tracks([Track])
    case suggestions([String])
    case notice(String)

    struct Track: Equatable {
        let id: String
        let note: String?
    }
}

/// Схема ответа для `output_config.format`. Порядок ключей — часть формата: модель пишет
/// их в порядке `properties`. У блока сначала содержимое, `type` — последним. Так тип блока
/// выбирается первым же ключом (они у всех разные), абзац печатается с первого слова,
/// а длинный текст не оказывается последним полем элемента: справка API предупреждает,
/// что иначе массив может оборваться после первого элемента, и советует ставить после
/// длинного текста короткое обязательное поле. По той же причине у трека `note` перед `id`.
enum AnswerSchema {
    static var jsonSchema: OrderedJSON {
        func object(_ properties: [(String, OrderedJSON)]) -> OrderedJSON {
            [
                "type": "object",
                "properties": .object(properties.map { (key: $0.0, value: $0.1) }),
                "required": .array(properties.map { .string($0.0) }),
                "additionalProperties": false,
            ]
        }
        func block(_ type: String, _ content: [(String, OrderedJSON)]) -> OrderedJSON {
            object(content + [("type", ["type": "string", "const": .string(type)])])
        }
        let string: OrderedJSON = ["type": "string"]
        let strings: OrderedJSON = ["type": "array", "items": string]
        let track = object([("note", ["type": ["string", "null"]]), ("id", string)])
        return object([
            ("blocks", [
                "type": "array",
                "items": [
                    "anyOf": [
                        block("text", [("text", string)]),
                        block("heading", [("heading", string)]),
                        block("item", [("id", string)]),
                        block("carousel", [("title", string), ("ids", strings)]),
                        block("tracks", [("items", ["type": "array", "items": track])]),
                        block("suggestions", [("options", strings)]),
                        block("notice", [("notice", string)]),
                    ],
                ],
            ]),
        ])
    }
}

enum AnswerStreamParser {
    /// Блоки из JSON ответа — в том числе оборванного на полуслове. Незаконченный блок
    /// показывается, только если это абзац: его текст печатается по мере прихода;
    /// карточки и остальное ждут, пока блок придёт целиком. Блок незнакомого типа или
    /// без обязательных полей пропускается.
    ///
    /// `finishedOnly` — только блоки, пришедшие целиком: так лента показывает ответ, пока
    /// он идёт, — блок за блоком (правка пользователя 2026-12-25). Незаконченный абзац
    /// нужен лишь в конце, когда ответ оборвался на лимите.
    static func blocks(from json: String, finishedOnly: Bool = false) -> [AnswerWire] {
        let scan = Scan(json)
        guard let root = scan.repaired(), let list = root["blocks"] as? [Any] else { return [] }
        return list.enumerated().compactMap { index, raw in
            guard let object = raw as? [String: Any], let wire = wire(from: object) else { return nil }
            if index >= scan.finishedBlocks {
                // Блок ещё пишется — пускаем только текст, и то если просят.
                guard !finishedOnly, case .text = wire else { return nil }
            }
            return wire
        }
    }

    private static let types: Set<String> = ["text", "heading", "item", "carousel", "tracks", "suggestions", "notice"]

    private static func wire(from object: [String: Any]) -> AnswerWire? {
        // `type` приходит последним (см. `AnswerSchema`): пока его нет или он недописан,
        // абзац узнаётся по ключу `text` — иначе текст пропадал бы из ленты на хвосте блока.
        let written = (object["type"] as? String).flatMap { types.contains($0) ? $0 : nil }
        let type = written ?? (object["text"] != nil ? "text" : nil)
        switch type {
        case "text":
            return (object["text"] as? String).flatMap { $0.isEmpty ? nil : .text($0) }
        case "heading":
            return (object["heading"] as? String).flatMap { $0.isEmpty ? nil : .heading($0) }
        case "item":
            return (object["id"] as? String).map { .item(id: $0) }
        case "carousel":
            guard let title = object["title"] as? String, let ids = object["ids"] as? [String] else { return nil }
            return .carousel(title: title, ids: ids)
        case "tracks":
            guard let items = object["items"] as? [[String: Any]] else { return nil }
            let tracks = items.compactMap { item -> AnswerWire.Track? in
                guard let id = item["id"] as? String else { return nil }
                let note = (item["note"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                return AnswerWire.Track(id: id, note: note)
            }
            return tracks.isEmpty ? nil : .tracks(tracks)
        case "suggestions":
            guard let options = object["options"] as? [String], !options.isEmpty else { return nil }
            return .suggestions(options)
        case "notice":
            return (object["notice"] as? String).flatMap { $0.isEmpty ? nil : .notice($0) }
        default:
            return nil
        }
    }

    /// Один проход по тексту: где мы оборвались и чем его закрыть.
    private struct Scan {
        private let text: [Character]
        /// Чем закрыть открытые скобки на конец текста — от внутренней к внешней
        private var closers: [Character] = []
        private var inString = false
        /// Запятые вне строк: место, где текст можно обрезать, и скобки, открытые в нём
        private var cuts: [(end: Int, closers: [Character])] = []
        /// Сколько элементов массива `blocks` закрыто — пришло целиком
        private(set) var finishedBlocks = 0

        init(_ json: String) {
            text = Array(json)
            var escaped = false
            for (offset, character) in text.enumerated() {
                if inString {
                    if escaped {
                        escaped = false
                    } else if character == "\\" {
                        escaped = true
                    } else if character == "\"" {
                        inString = false
                    }
                    continue
                }
                switch character {
                case "\"": inString = true
                case "{": closers.append("}")
                case "[": closers.append("]")
                case "}", "]":
                    if !closers.isEmpty { closers.removeLast() }
                    // Корень и массив `blocks` остались открыты — закрылся сам блок.
                    if character == "}", closers.count == 2 { finishedBlocks += 1 }
                case ",":
                    cuts.append((offset, closers))
                default:
                    break
                }
            }
        }

        /// Разобранный объект: текст как есть, закрытый по скобкам; не разбирается —
        /// обрезаем по последней запятой и пробуем снова. В потоке значение приходит
        /// почти целиком, так что хватает одной-двух попыток.
        func repaired() -> [String: Any]? {
            var head = text
            if inString {
                head = Self.trimmingBrokenEscape(head)
                head.append("\"")
            }
            if let object = Self.parse(head, closers) { return object }
            for cut in cuts.reversed() {
                if let object = Self.parse(Array(text[..<cut.end]), cut.closers) { return object }
            }
            return nil
        }

        private static func parse(_ head: [Character], _ closers: [Character]) -> [String: Any]? {
            let candidate = String(head) + String(closers.reversed())
            guard let data = candidate.data(using: .utf8) else { return nil }
            return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        }

        /// Строка оборвалась посреди экранирования — `\` или `\u12`: недописанное убираем.
        private static func trimmingBrokenEscape(_ characters: [Character]) -> [Character] {
            var result = characters
            // Нечётное число обратных косых в хвосте — последняя ничего не экранирует.
            var slashes = 0
            for character in result.reversed() {
                guard character == "\\" else { break }
                slashes += 1
            }
            if slashes % 2 == 1 {
                result.removeLast()
                return result
            }
            // `\uXXXX` без всех четырёх цифр.
            let tail = result.suffix(6)
            if let start = tail.lastIndex(of: "\\"), start + 1 < result.count, result[start + 1] == "u",
               result.count - start < 6 {
                // Косая должна сама быть экранирующей, а не экранированной.
                var before = 0
                var cursor = start - 1
                while cursor >= 0, result[cursor] == "\\" {
                    before += 1
                    cursor -= 1
                }
                if before % 2 == 0 { result.removeSubrange(start...) }
            }
            return result
        }
    }
}
