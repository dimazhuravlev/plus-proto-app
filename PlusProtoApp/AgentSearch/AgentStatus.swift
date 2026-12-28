import Foundation

// Строка статуса, пока агент готовит ответ (правка пользователя 2026-12-25): не сухое
// «Ищу в интернете», а короткая игривая фраза по теме запроса — глагол с дополнением
// и многоточие, без анимации точек. Без SwiftUI и моделей приложения — проверяется
// `scripts/check-agent-intent.sh`.

/// О чём запрос — от этого зависит, какой фразой агент говорит, чем он занят.
enum StatusTopic: CaseIterable {
    case music, movies, books, general

    /// Тема по словам запроса; не ясно — `general`. Это не маршрутизация, а только выбор
    /// фразы: ошибка стоит одной шутки не в тему.
    static func detect(in query: String) -> StatusTopic {
        let folded = query.lowercased().replacingOccurrences(of: "ё", with: "е")
        let words = folded.split { !$0.isLetter && !$0.isNumber }.map(String.init)
        func score(_ stems: [String]) -> Int {
            words.filter { word in stems.contains(where: word.hasPrefix) }.count
        }
        let scores: [(topic: StatusTopic, score: Int)] = [
            (.movies, score(movieStems)), (.music, score(musicStems)), (.books, score(bookStems)),
        ]
        // При равенстве — первая по списку: `max(by:)` держит первый максимум.
        guard let best = scores.max(by: { $0.score < $1.score }), best.score > 0 else { return .general }
        return best.topic
    }

    /// Начала слов, выдающих тему.
    private static let movieStems = [
        "фильм", "кино", "сериал", "режиссер", "актер", "актрис", "смотреть", "посмотреть",
        "концовк", "финал", "сцен", "мультфильм", "мультик", "аниме", "экранизац", "трейлер",
    ]
    private static let musicStems = [
        "альбом", "песн", "трек", "музык", "групп", "слушать", "послушать", "исполнител",
        "певец", "певиц", "концерт", "сингл", "пластинк", "дискограф", "гитар", "записыва",
        "рок", "джаз", "рэп",
    ]
    private static let bookStems = [
        "книг", "роман", "читать", "почитать", "прочитать", "автор", "писател", "повест",
        "рассказ", "стих", "поэт", "поэм", "цитат", "литератур",
    ]
}

/// Чем агент занят.
enum StatusStage {
    /// Думает над запросом или пишет ответ
    case thinking
    /// Ищет в каталоге приложения
    case catalog
    /// Ищет в интернете
    case web
}

/// Фразы статуса. Стиль задан пользователем («Натягиваю струны», «Настраиваю гитару»),
/// тексты утверждены им 2026-12-25; новые — только с его утверждения.
enum AgentStatusCopy {
    static func phrases(_ stage: StatusStage, _ topic: StatusTopic) -> [String] {
        switch (stage, topic) {
        case (.web, _):
            ["Ныряю в интернет…", "Расспрашиваю интернет…", "Забрасываю сети…"]
        case (.thinking, .music):
            ["Настраиваю гитару…", "Натягиваю струны…", "Ловлю ритм…"]
        case (.catalog, .music):
            ["Перебираю пластинки…", "Кручу винил…", "Листаю дискографию…"]
        case (.thinking, .movies):
            ["Заряжаю плёнку…", "Гашу свет в зале…", "Жарю попкорн…"]
        case (.catalog, .movies):
            ["Мотаю плёнку…", "Листаю афишу…", "Ищу нужный кадр…"]
        case (.thinking, .books):
            ["Листаю страницы…", "Точу карандаш…", "Сдуваю пыль с полки…"]
        case (.catalog, .books):
            ["Брожу между полками…", "Перебираю корешки…", "Ищу закладку…"]
        case (.thinking, .general):
            ["Собираюсь с мыслями…", "Навожу резкость…", "Завариваю чай…"]
        case (.catalog, .general):
            ["Роюсь в каталоге…", "Заглядываю на полки…"]
        }
    }

    /// Случайная фраза стадии — не та, что только что была на экране.
    static func phrase(_ stage: StatusStage, _ topic: StatusTopic, avoiding last: String? = nil) -> String {
        let pool = phrases(stage, topic)
        return pool.filter { $0 != last }.randomElement() ?? pool[0]
    }
}

/// Статус одного ответа: фраза меняется только вместе со стадией — несколько вызовов
/// инструментов подряд строку не дёргают.
struct AgentStatusTicker {
    private(set) var topic: StatusTopic
    private var stage: StatusStage?
    private var shown: String?

    init(query: String) {
        topic = StatusTopic.detect(in: query)
    }

    /// Фраза для стадии: та же стадия — та же фраза, новая — новая.
    mutating func enter(_ stage: StatusStage) -> String {
        if stage == self.stage, let shown { return shown }
        self.stage = stage
        let phrase = AgentStatusCopy.phrase(stage, topic, avoiding: shown)
        shown = phrase
        return phrase
    }

    /// Тему подсказали вызовы инструментов. Уточняется только неясная: слова запроса
    /// важнее, а уже показанная фраза не меняется.
    mutating func refine(_ found: StatusTopic?) {
        if topic == .general, let found { topic = found }
    }
}
