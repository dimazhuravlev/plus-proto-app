import Foundation

/// Статья Википедии текстом — источник фактов для агента (`AgentToolbox`, инструмент
/// `get_wiki`; задача пользователя 2026-12-28: агент писал всё по памяти). История
/// создания, участники, контекст, приём критикой — то, чего нет в каталоге.
///
/// Один бесплатный запрос без ключа: поиск по тексту и текст первой найденной страницы
/// сразу. Заголовки разделов остаются в тексте (`== Раздел ==`) — по ним модель видит
/// устройство статьи.
actor WikipediaArticles {
    static let shared = WikipediaArticles()

    enum Language: String, Sendable {
        case ru, en
    }

    struct Article: Sendable {
        let title: String
        let language: Language
        let text: String
        /// Статья длиннее лимита: в `text` её начало
        let isTruncated: Bool
    }

    private enum Limits {
        /// Знаков статьи на один ответ инструмента: вводка и первые разделы. Больше —
        /// дороже каждому следующему обращению к модели, а хвост статьи обычно списки.
        static let characters = 10_000
    }

    /// Ответы на процесс — и пустые тоже: повторный вопрос о той же вещи бесплатен.
    private var cache: [String: Article?] = [:]
    private let session: URLSession

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 8
        // Правила Викимедиа: запросы без внятного User-Agent режут.
        config.httpAdditionalHeaders = ["User-Agent": "PlusProto/1.0 (iOS prototype)"]
        session = URLSession(configuration: config)
    }

    /// Первая статья по запросу или `nil`: ничего не нашлось, статья пуста, сеть не ответила.
    func article(matching query: String, language: Language) async -> Article? {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let key = language.rawValue + ":" + text.lowercased()
        if let cached = cache[key] { return cached }
        let found = await fetch(text, language: language)
        guard !Task.isCancelled else { return found }
        cache[key] = found
        return found
    }

    private func fetch(_ query: String, language: Language) async -> Article? {
        var components = URLComponents(string: "https://\(language.rawValue).wikipedia.org/w/api.php")
        components?.queryItems = [
            URLQueryItem(name: "action", value: "query"),
            URLQueryItem(name: "generator", value: "search"),
            URLQueryItem(name: "gsrsearch", value: query),
            URLQueryItem(name: "gsrlimit", value: "1"),
            URLQueryItem(name: "prop", value: "extracts"),
            URLQueryItem(name: "explaintext", value: "1"),
            URLQueryItem(name: "exsectionformat", value: "wiki"),
            URLQueryItem(name: "redirects", value: "1"),
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "formatversion", value: "2"),
        ]
        guard
            let url = components?.url,
            let result = try? await session.data(from: url),
            (result.1 as? HTTPURLResponse)?.statusCode == 200,
            let page = (try? JSONDecoder().decode(Response.self, from: result.0))?.query?.pages?.first,
            let extract = page.extract?.trimmingCharacters(in: .whitespacesAndNewlines),
            !extract.isEmpty
        else { return nil }
        let isTruncated = extract.count > Limits.characters
        return Article(
            title: page.title,
            language: language,
            text: isTruncated ? String(extract.prefix(Limits.characters)) : extract,
            isTruncated: isTruncated
        )
    }

    private struct Response: Decodable {
        let query: Query?

        struct Query: Decodable {
            let pages: [Page]?
        }

        struct Page: Decodable {
            let title: String
            let extract: String?
        }
    }
}
