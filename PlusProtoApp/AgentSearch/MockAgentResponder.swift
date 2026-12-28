import Foundation

/// Заготовленные ответы (docs/AGENT_SEARCH.md, «Этапы»): отвечают, когда ключа Claude нет
/// или стоит `-debugAgentMock 1`, — ленту и блоки можно смотреть и править без модели
/// и без расходов. Ведёт себя как агент: сначала
/// «инструменты» — настоящие запросы к Deezer за карточками, — потом ответ, где текст
/// печатается по словам, а карточки встают целиком.
///
/// Тексты — заглушки для вёрстки, не продуктовая копия: их заменит ответ модели.
/// Карточки настоящие: альбом и треки находятся поиском Deezer; не нашлись — блока нет.
struct MockAgentResponder: AgentResponder {
    private enum Pace {
        /// Пауза между блоками — примерно как поток ответа модели: блок приходит целиком.
        static let block: Duration = .milliseconds(400)
    }

    private struct TrackNote {
        let query: String
        /// Часть названия, по которой узнаём нужный трек в ответе поиска
        let title: String
        let note: String
    }

    private enum Step {
        case paragraph(String)
        case heading(String)
        case album
        case tracks
        case suggestions([String])
        case notice(String)
    }

    private struct Script {
        var status: String? = nil
        var albumQuery: String? = nil
        /// Начало названия альбома: по вхождению поиск отдаёт и сборники с тем же словом
        /// («Landscape Tantrums (Unfinished Original Recordings Of De-Loused…)»).
        var albumTitle = ""
        var tracks: [TrackNote] = []
        let steps: [Step]
    }

    func respond(to query: String, history: [ChatTurn], search: SearchState) -> AsyncStream<AgentEvent> {
        let script = Self.script(for: query, history: history)
        return AsyncStream { continuation in
            let task = Task { @MainActor in
                await Self.play(script, into: continuation)
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    // MARK: Проигрывание

    private static func play(_ script: Script, into out: AsyncStream<AgentEvent>.Continuation) async {
        if let status = script.status { out.yield(.status(status)) }
        // «Инструменты» — все разом, до первого слова ответа.
        async let foundAlbum = album(script)
        async let foundTracks = tracks(script)
        let (album, tracks) = await (foundAlbum, foundTracks)

        for step in script.steps {
            guard !Task.isCancelled else { return }
            switch step {
            case .paragraph(let text):
                out.yield(.block(.text(text)))
            case .heading(let title):
                out.yield(.block(.heading(title)))
            case .album:
                if let album { out.yield(.block(.item(album))) }
            case .tracks:
                if !tracks.isEmpty { out.yield(.block(.tracks(tracks))) }
            case .suggestions(let options):
                out.yield(.block(.suggestions(options)))
            case .notice(let text):
                out.yield(.block(.notice(text)))
            }
            try? await Task.sleep(for: Pace.block)
        }
    }

    private static func album(_ script: Script) async -> SearchHit? {
        guard let query = script.albumQuery,
              let found = try? await DeezerService.shared.searchAlbums(query: query, limit: 5)
        else { return nil }
        let title = script.albumTitle.lowercased()
        return found.map(SearchHit.init(album:))
            .first { $0.title.lowercased().hasPrefix(title) }
    }

    /// Треки — в порядке сценария; не найденный пропускается вместе со своим комментарием.
    private static func tracks(_ script: Script) async -> [AnswerTrack] {
        await withTaskGroup(of: (Int, AnswerTrack?).self) { group in
            for (index, entry) in script.tracks.enumerated() {
                group.addTask {
                    guard let found = try? await DeezerService.shared.searchTracks(query: entry.query, limit: 5),
                          let hit = found.map(SearchHit.init(track:))
                              .first(where: { $0.title.localizedCaseInsensitiveContains(entry.title) })
                    else { return (index, nil) }
                    return (index, AnswerTrack(hit: hit, note: entry.note))
                }
            }
            var found: [(Int, AnswerTrack)] = []
            for await (index, track) in group {
                if let track { found.append((index, track)) }
            }
            return found.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }

    // MARK: Сценарии

    private static func script(for query: String, history: [ChatTurn]) -> Script {
        let text = query.lowercased()
        func mentionsBand(_ text: String) -> Bool { text.contains("volta") || text.contains("вольта") }
        // «А второй альбом?» — продолжение разговора о группе, без её имени в запросе.
        let continuesBand = history.last.map { mentionsBand($0.query.lowercased()) } ?? false
        let asksSecond = text.contains("втор") || text.contains("frances")

        if asksSecond, mentionsBand(text) || continuesBand { return secondAlbum }
        if mentionsBand(text) { return firstAlbum }
        return fallback
    }

    private static let firstAlbum = Script(
        status: AgentStatusCopy.phrase(.catalog, .music),
        albumQuery: "The Mars Volta De-Loused in the Comatorium",
        albumTitle: "De-Loused in the Comatorium",
        tracks: [
            TrackNote(
                query: "The Mars Volta Inertiatic ESP",
                title: "Inertiatic",
                note: "Первая полноценная вещь после короткого вступления и один из синглов альбома: ломаный ритм и высокий вокал Бикслера-Савалы."
            ),
            TrackNote(
                query: "The Mars Volta Drunkship of Lanterns",
                title: "Drunkship",
                note: "Латиноамериканская перкуссия поверх тяжёлых гитар — сочетание, которое станет для группы фирменным."
            ),
            TrackNote(
                query: "The Mars Volta Cicatriz ESP",
                title: "Cicatriz",
                note: "Двенадцать минут с долгой импровизацией в середине. В записи участвовал Джон Фрушанте."
            ),
            TrackNote(
                query: "The Mars Volta Televators",
                title: "Televators",
                note: "Самая тихая вещь пластинки — акустическая баллада, тоже выходившая синглом."
            ),
        ],
        steps: [
            .paragraph("«De-Loused in the Comatorium» — дебютный альбом The Mars Volta, он вышел в 2003 году. Группу собрали Седрик Бикслер-Савала и Омар Родригес-Лопес после распада At the Drive-In, продюсировал запись Рик Рубин."),
            .album,
            .paragraph("Это концептуальная пластинка: её герой Серпин Такст впадает в кому после передозировки и путешествует по собственному сознанию. История посвящена другу музыкантов, художнику Хулио Венегасу. Партии баса записал Фли из Red Hot Chili Peppers."),
            .heading("С чего начать"),
            .tracks,
            .suggestions(["А второй альбом?"]),
        ]
    )

    private static let secondAlbum = Script(
        status: AgentStatusCopy.phrase(.catalog, .music),
        albumQuery: "The Mars Volta Frances the Mute",
        albumTitle: "Frances the Mute",
        tracks: [
            TrackNote(
                query: "The Mars Volta The Widow",
                title: "Widow",
                note: "Самая короткая и самая известная песня альбома — единственный сингл группы, попавший в Billboard Hot 100."
            ),
            TrackNote(
                query: "The Mars Volta L'Via L'Viaquez",
                title: "Viaquez",
                note: "Тяжёлый рок на испанском чередуется с сальсой; гитарные соло сыграл Джон Фрушанте."
            ),
        ],
        steps: [
            .paragraph("Второй альбом — «Frances the Mute», вышел в 2005 году. Он длиннее и сложнее дебюта: пять композиций на 77 минут, а финальная «Cassandra Gemini» идёт больше получаса."),
            .album,
            .paragraph("Сюжет вырос из дневника, который участник группы Джереми Уорд нашёл в чужой машине: его автор разыскивал своих кровных родителей. Уорд умер в 2003 году, незадолго до выхода дебютного альбома."),
            .heading("С чего начать"),
            .tracks,
        ]
    )

    private static let fallback = Script(steps: [
        .notice("Пока отвечаю только на заготовленные вопросы — модель подключим на следующем этапе."),
        .suggestions(["Расскажи про первый альбом The Mars Volta"]),
    ])
}
