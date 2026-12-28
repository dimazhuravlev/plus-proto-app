import Foundation

/// Трек ответа с необязательным комментарием агента — он стоит абзацем над строкой трека.
struct AnswerTrack: Identifiable, Equatable {
    let hit: SearchHit
    var note: String? = nil

    var id: String { hit.id }
}

/// Блок ответа в ленте агентского поиска (docs/AGENT_SEARCH.md, «Ответ — список блоков»).
/// Ответ — список таких блоков сверху вниз; новый вид ответа — новый кейс и его рендер
/// в `AnswerBlockView`. Карточки блоков — только настоящие `SearchHit` из наших сервисов:
/// модель называет идентификаторы, а не придумывает сущности.
enum AnswerBlock: Equatable {
    /// Абзац текста
    case text(String)
    /// Заголовок раздела ответа
    case heading(String)
    /// Один айтем строкой — альбом, исполнитель, фильм, книга, персона
    case item(SearchHit)
    /// Ряд айтемов одного раздела — и выдача простого запроса, и подборка агента
    case carousel(kind: SearchState.Section.Kind, title: String, hits: [SearchHit])
    /// Треки, у каждого — необязательный комментарий
    case tracks([AnswerTrack])
    /// Подсказки продолжения: тап отправляет подсказку следующим запросом
    case suggestions([String])
    /// Служебная реплика: ничего не нашлось, нет сети, запрос не по теме
    case notice(String)
}

/// Что приходит от агента, пока он отвечает (`AgentResponder`).
enum AgentEvent {
    /// Чем агент занят, пока показать нечего
    case status(String)
    /// Готовый блок — встаёт в ленту целиком
    case block(AnswerBlock)
    /// Весь ответ на эту минуту — заменяет блоки хода. Так отвечает модель: её JSON
    /// разбирается заново с каждым куском, и в ленту идут блоки, пришедшие целиком
    case blocks([AnswerBlock])
}

/// Кто отвечает на запрос «поговорить»: модель с инструментами поверх наших сервисов
/// (`ClaudeAgentResponder`) или заготовленные ответы (`MockAgentResponder`) — без ключа,
/// в CI и для правки вёрстки. Граница нужна, чтобы провайдера модели можно было сменить,
/// не трогая ленту.
@MainActor
protocol AgentResponder {
    /// Поток событий одного ответа. Конец потока — ответ готов; отмена задачи его обрывает.
    /// `search` — нынешний поиск: им инструменты агента ищут кино и книги.
    func respond(to query: String, history: [ChatTurn], search: SearchState) -> AsyncStream<AgentEvent>
}
