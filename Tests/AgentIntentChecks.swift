@main enum AgentIntentChecks {
    /// Фразы статуса: тема по словам запроса, короткая фраза с многоточием, фраза
    /// меняется только со стадией.
    private static func statuses() {
        let topics: [(String, StatusTopic)] = [
            ("Что посмотреть вечером?", .movies),
            ("Волчок в финале «Начала» упал?", .movies),
            ("Что послушать после The Mars Volta?", .music),
            ("Расскажи про первый альбом The Mars Volta", .music),
            ("С какой книги начать Стругацких?", .books),
            ("Чем «Дюна» Вильнёва отличается от книги?", .books),
            ("Что нового у Radiohead?", .general),
            ("Титаник", .general),
        ]
        for (query, topic) in topics {
            precondition(StatusTopic.detect(in: query) == topic, "topic: \(query)")
        }
        for stage in [StatusStage.thinking, .catalog, .web] {
            for topic in StatusTopic.allCases {
                let pool = AgentStatusCopy.phrases(stage, topic)
                precondition(pool.count > 1 && Set(pool).count == pool.count, "pool: \(pool)")
                for phrase in pool {
                    precondition(phrase.hasSuffix("…") && phrase.count <= 24, "phrase: \(phrase)")
                    precondition(AgentStatusCopy.phrase(stage, topic, avoiding: phrase) != phrase)
                }
            }
        }
        var ticker = AgentStatusTicker(query: "Что нового у Radiohead?")
        let thinking = ticker.enter(.thinking)
        precondition(ticker.enter(.thinking) == thinking, "same stage keeps the phrase")
        ticker.refine(.music)
        precondition(ticker.topic == .music)
        ticker.refine(.books)
        precondition(ticker.topic == .music, "only an unclear topic is refined")
        let searching = ticker.enter(.catalog)
        precondition(AgentStatusCopy.phrases(.catalog, .music).contains(searching), searching)
        precondition(ticker.enter(.catalog) == searching)
    }

    static func main() {
        statuses()
        // Пресеты пустой ленты: непустые и без повторов.
        precondition(!ChatPresets.queries.isEmpty)
        precondition(Set(ChatPresets.queries).count == ChatPresets.queries.count)
        for text in ChatPresets.queries {
            precondition(!text.trimmingCharacters(in: .whitespaces).isEmpty, "preset: \(text)")
        }
        print("PASS: agent status phrases and chat presets")
    }
}
