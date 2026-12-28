import Foundation

/// JSON с заданным порядком ключей. Словари Swift порядок не хранят — он свой на каждый
/// запуск, — а запросу к модели он важен: ключи ответа модель пишет в порядке `properties`
/// схемы, и ответ, начатый с другого ключа, API обрывает (`schema_enforcement_failed`).
/// Тот же порядок держат инструкция и пересказ истории (docs/AGENT_SEARCH.md, «API Claude»).
/// Без SwiftUI и моделей приложения — проверяется `scripts/check-agent-stream.sh`.
indirect enum OrderedJSON {
    case null
    case bool(Bool)
    case string(String)
    case array([OrderedJSON])
    /// Ключи — в порядке записи
    case object([(key: String, value: OrderedJSON)])
    /// Готовое значение Foundation: словарь, массив, число, строка. Порядок ключей в нём
    /// не важен — пишутся по алфавиту, чтобы запрос не менялся от запуска к запуску.
    case plain(Any)

    var text: String {
        switch self {
        case .null:
            "null"
        case .bool(let value):
            value ? "true" : "false"
        case .string(let value):
            Self.fragment(value)
        case .array(let items):
            "[" + items.map(\.text).joined(separator: ",") + "]"
        case .object(let pairs):
            "{" + pairs.map { Self.fragment($0.key) + ":" + $0.value.text }.joined(separator: ",") + "}"
        case .plain(let value):
            Self.fragment(value)
        }
    }

    var data: Data {
        Data(text.utf8)
    }

    /// Значение Foundation как JSON. Не JSON (дата, свой тип) — `null`: `JSONSerialization`
    /// на таком падает исключением, которое в Swift не перехватить.
    private static func fragment(_ value: Any) -> String {
        let isContainer = value is [Any] || value is [String: Any]
        let isScalar = value is String || value is NSNumber || value is NSNull
        guard isContainer ? JSONSerialization.isValidJSONObject(value) : isScalar,
              let data = try? JSONSerialization.data(
                  withJSONObject: value,
                  options: [.sortedKeys, .fragmentsAllowed, .withoutEscapingSlashes]
              ),
              let text = String(data: data, encoding: .utf8)
        else { return "null" }
        return text
    }
}

extension OrderedJSON: ExpressibleByNilLiteral, ExpressibleByBooleanLiteral, ExpressibleByStringLiteral,
    ExpressibleByArrayLiteral, ExpressibleByDictionaryLiteral {
    init(nilLiteral: ()) {
        self = .null
    }

    init(booleanLiteral value: Bool) {
        self = .bool(value)
    }

    init(stringLiteral value: String) {
        self = .string(value)
    }

    init(arrayLiteral elements: OrderedJSON...) {
        self = .array(elements)
    }

    init(dictionaryLiteral elements: (String, OrderedJSON)...) {
        self = .object(elements.map { (key: $0.0, value: $0.1) })
    }
}
