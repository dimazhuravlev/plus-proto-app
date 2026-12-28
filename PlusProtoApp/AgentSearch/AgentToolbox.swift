import Foundation

/// Инструменты агента и реестр карточек (docs/AGENT_SEARCH.md, «Агент»).
///
/// Инструменты — тонкие обёртки над теми же сервисами, что у обычного поиска. Каждый
/// найденный айтем попадает в реестр «идентификатор → карточка», а модели уходят только
/// факты и идентификаторы. Блоки ответа называют карточки идентификаторами, и в ленту
/// встаёт лишь то, что есть в реестре: выдуманной карточки появиться не может.
///
/// Реестр живёт всю сессию: в продолжении разговора модель ссылается на карточки
/// прежних ходов.
@MainActor
final class AgentToolbox {
    private var hits: [String: SearchHit] = [:]
    /// Поисков по кино и книгам за текущий ответ: Кинопоиск — 200 запросов в сутки на ключ,
    /// Google Books — запрос в секунду на всё приложение.
    private var broadSearches = 0
    /// Обращений за данными на текущий ответ — те же квоты, плюс токены: каждый результат
    /// модель читает заново на каждом следующем обращении.
    private var movieRequests = 0
    private var personLookups = 0
    private var bookRequests = 0
    private var wikiArticles = 0

    private enum Limits {
        static let broadSearches = 3
        static let artists = 3
        static let albums = 6
        static let tracks = 6
        static let discography = 40
        /// Запросов в интернет на один ответ: на один факт обычно уходит один-три.
        static let webSearches = 3
        /// Карточек фильма из сети Кинопоиска; фильм из запаса на диске и из выдачи поиска
        /// в счёт не идёт.
        static let movieRequests = 3
        /// Фильмография — три запроса Кинопоиска: поиск персоны, персона, пачка фильмов.
        static let personLookups = 1
        static let bookRequests = 2
        static let wikiArticles = 3
        static let cast = 10
        static let similar = 6
        /// Фильмов фильмографии в ответе инструмента — самые высокие по рейтингу.
        static let filmography = 25
        static let related = 10
        /// Знаков описания фильма и аннотации книги.
        static let description = 1_500
    }

    /// Новый ответ — счётчики дорогих обращений с нуля.
    func beginAnswer() {
        broadSearches = 0
        movieRequests = 0
        personLookups = 0
        bookRequests = 0
        wikiArticles = 0
    }

    // MARK: Описания для модели

    /// Инструменты запроса. `strict` — аргументы строго по схеме; `eager_input_streaming` —
    /// по умолчанию для потоковых запросов со своими инструментами (справка `claude-api`).
    static var definitions: [[String: Any]] {
        func tool(_ name: String, _ description: String, _ properties: [String: Any]) -> [String: Any] {
            [
                "name": name,
                "description": description,
                "strict": true,
                "eager_input_streaming": true,
                "input_schema": [
                    "type": "object",
                    "properties": properties,
                    "required": Array(properties.keys).sorted(),
                    "additionalProperties": false,
                ],
            ]
        }
        return [
            tool(
                "search_catalog",
                "Ищет в каталоге приложения исполнителей, альбомы, треки, фильмы, сериалы и книги по названию или имени. Вызывай перед тем, как показать карточку: карточки ставятся только по идентификаторам из результатов инструментов. Запрос — название или имя, а не описание. domain: music — только музыка, быстро и без ограничений; movies, books и all — кино и книги, не больше трёх таких вызовов на ответ.",
                [
                    "query": ["type": "string", "description": "Название или имя, как его ищут в каталоге"],
                    "domain": ["type": "string", "enum": ["music", "movies", "books", "all"]],
                ]
            ),
            tool(
                "get_artist_albums",
                "Дискография исполнителя с датами выхода, от ранних к поздним. Вызывай, когда нужен первый, последний или конкретный альбом исполнителя.",
                ["artist_id": ["type": "string", "description": "Идентификатор вида artist-123 из search_catalog"]]
            ),
            tool(
                "get_album_tracks",
                "Треклист альбома по порядку и данные альбома: дата выхода, лейбл, длительность. Вызывай, когда рассказываешь об альбоме или о его треках.",
                ["album_id": ["type": "string", "description": "Идентификатор вида album-123 из search_catalog или get_artist_albums"]]
            ),
            tool(
                "get_related_artists",
                "Похожие исполнители по данным каталога, с идентификаторами для карточек. Вызывай, когда просят что-то похожее или спрашивают, что слушать дальше.",
                ["artist_id": ["type": "string", "description": "Идентификатор вида artist-123 из search_catalog"]]
            ),
            tool(
                "get_movie",
                "Данные фильма или сериала из каталога: описание, год, страны, жанры, режиссёр, актёры с ролями, рейтинги, хронометраж, похожие фильмы. Вызывай, когда рассказываешь о конкретном фильме или сериале: факты бери отсюда, а не по памяти. Не больше трёх вызовов на ответ.",
                ["movie_id": ["type": "string", "description": "Идентификатор вида movie-123 из search_catalog или get_person"]]
            ),
            tool(
                "get_person",
                "Режиссёр или актёр из каталога: идентификатор его карточки и фильмография — фильмы с годами, рейтингами и идентификаторами для карточек. Вызывай, когда спрашивают о человеке или о его фильмах: поиск по каталогу находит фильмы о нём, а не его работы. Один вызов на ответ.",
                [
                    "name": ["type": "string", "description": "Имя и фамилия по-русски"],
                    "profession": ["type": "string", "enum": ["director", "actor"]],
                ]
            ),
            tool(
                "get_book",
                "Данные книги из каталога: аннотация, авторы, год издания, издательство, объём, категории. Вызывай, когда рассказываешь о конкретной книге. Не больше двух вызовов на ответ.",
                ["book_id": ["type": "string", "description": "Идентификатор вида book-abc из search_catalog"]]
            ),
            tool(
                "get_wiki",
                "Статья Википедии текстом: история создания, участники, контекст, приём критикой, биография. Вызывай, когда рассказываешь о вещи или человеке подробно: факты бери отсюда, а не по памяти. Карточек статья не даёт. Не больше трёх вызовов на ответ.",
                [
                    "query": ["type": "string", "description": "Название статьи, можно с уточнением: «Навигатор альбом Аквариум»"],
                    "lang": [
                        "type": "string",
                        "enum": ["ru", "en"],
                        "description": "ru — русская Википедия; en — английская: о зарубежной музыке и кино там обычно подробнее",
                    ],
                ]
            ),
        ]
    }

    /// Поиск в интернете — серверный инструмент API: запускает его сам API, результаты
    /// приходят в том же ответе. `allowed_callers: direct` — модель зовёт поиск напрямую,
    /// без промежуточного исполнения кода: так быстрее. Источники в ленте не показываем
    /// (решение пользователя 2026-12-25; docs/AGENT_SEARCH.md).
    static let webSearch: [String: Any] = [
        "type": "web_search_20260318",
        "name": webSearchName,
        "max_uses": Limits.webSearches,
        "allowed_callers": ["direct"],
    ]

    static let webSearchName = "web_search"

    /// Чем занят агент, пока инструмент работает, — по стадии выбирается фраза статуса
    /// (`AgentStatusCopy`).
    static func stage(for tool: String) -> StatusStage {
        tool == webSearchName || tool == "get_wiki" ? .web : .catalog
    }

    /// Тема, которую выдаёт вызов: дискография и треклист — музыка, у поиска по каталогу —
    /// его раздел (`domain`).
    static func topic(for call: ClaudeToolCall) -> StatusTopic? {
        switch call.name {
        case "get_artist_albums", "get_album_tracks", "get_related_artists":
            .music
        case "get_movie", "get_person":
            .movies
        case "get_book":
            .books
        case "search_catalog":
            switch call.input?["domain"] as? String {
            case "music": .music
            case "movies": .movies
            case "books": .books
            default: nil
            }
        default:
            nil
        }
    }

    // MARK: Запуск

    /// Результат инструмента — текст для модели и признак ошибки.
    func run(_ call: ClaudeToolCall, search: SearchState) async -> (content: String, isError: Bool) {
        // Аргументы не разобрались — инструмент не запускаем, сырой текст возвращаем
        // модели ошибкой: она повторит вызов (справка `claude-api`, Eager input streaming).
        guard let input = call.input else {
            return (Self.json(["INVALID_JSON": call.rawInput]), true)
        }
        switch call.name {
        case "search_catalog":
            guard let query = input["query"] as? String, let domain = input["domain"] as? String else {
                return failure("Нужны query и domain")
            }
            return await searchCatalog(query, domain: domain, search: search)
        case "get_artist_albums":
            guard let id = input["artist_id"] as? String, let number = Self.number(in: id, prefix: "artist-") else {
                return failure("Нужен artist_id вида artist-123")
            }
            return await artistAlbums(id, number)
        case "get_album_tracks":
            guard let id = input["album_id"] as? String, let number = Self.number(in: id, prefix: "album-") else {
                return failure("Нужен album_id вида album-123")
            }
            return await albumTracks(id, number)
        case "get_related_artists":
            guard let id = input["artist_id"] as? String, let number = Self.number(in: id, prefix: "artist-") else {
                return failure("Нужен artist_id вида artist-123")
            }
            return await relatedArtists(number)
        case "get_movie":
            guard let id = input["movie_id"] as? String, let number = Self.number(in: id, prefix: "movie-") else {
                return failure("Нужен movie_id вида movie-123")
            }
            return await movieDetails(id, number)
        case "get_person":
            guard let name = input["name"] as? String, let profession = input["profession"] as? String else {
                return failure("Нужны name и profession")
            }
            return await personFilms(name: name, profession: profession)
        case "get_book":
            guard let id = input["book_id"] as? String, id.hasPrefix("book-") else {
                return failure("Нужен book_id вида book-abc")
            }
            return await bookDetails(id)
        case "get_wiki":
            guard let query = input["query"] as? String, let lang = input["lang"] as? String else {
                return failure("Нужны query и lang")
            }
            return await wikiArticle(query, lang: lang)
        default:
            return failure("Нет такого инструмента: \(call.name)")
        }
    }

    private func searchCatalog(_ query: String, domain: String, search: SearchState) async -> (String, Bool) {
        if domain == "music" {
            return await searchMusic(query)
        }
        guard broadSearches < Limits.broadSearches else {
            return failure("Лимит поисков по кино и книгам на этот ответ исчерпан. Ответь по тому, что уже найдено")
        }
        broadSearches += 1
        switch await search.lookup(query) {
        case .sections(let sections):
            let wanted = sections.filter { section in
                switch domain {
                case "movies": section.id == .movies
                case "books": section.id == .books
                default: true
                }
            }
            // Моки книжных серий, сериалов и полок и станция — не каталог: экрана у них нет.
            let found = wanted.flatMap(\.domain.hits).filter { hit in
                switch hit.kind {
                case .series, .serial, .shelf, .station: false
                default: true
                }
            }
            return success(register(found))
        case .empty:
            return success([])
        case .offline, .failed, .cancelled:
            return failure("Поиск сейчас недоступен")
        }
    }

    /// Музыка — прямо в Deezer: без Кинопоиска и Книг, поэтому без ограничений.
    private func searchMusic(_ query: String) async -> (String, Bool) {
        async let artists = try? DeezerService.shared.searchArtists(query: query, limit: Limits.artists)
        async let albums = try? DeezerService.shared.searchAlbums(query: query, limit: Limits.albums)
        async let tracks = try? DeezerService.shared.searchTracks(query: query, limit: Limits.tracks)
        let (foundArtists, foundAlbums, foundTracks) = await (artists, albums, tracks)
        guard foundArtists != nil || foundAlbums != nil || foundTracks != nil else {
            return failure("Поиск музыки сейчас недоступен")
        }
        let found = (foundArtists ?? []).filter(\.hasPhoto).map(SearchHit.init(artist:))
            + (foundAlbums ?? []).map(SearchHit.init(album:))
            + (foundTracks ?? []).map(SearchHit.init(track:))
        return success(register(found))
    }

    private func artistAlbums(_ id: String, _ number: Int) async -> (String, Bool) {
        guard let albums = try? await DeezerService.shared.artistAlbums(id: number, limit: 50) else {
            return failure("Дискография сейчас недоступна")
        }
        let artist = hits[id]?.title ?? ""
        let sorted = albums
            .sorted { ($0.releaseDate ?? "9999") < ($1.releaseDate ?? "9999") }
            .prefix(Limits.discography)
        let entries: [[String: Any]] = sorted.map { album in
            let hit = albumHit(album, artist: artist)
            hits[hit.id] = hit
            var entry: [String: Any] = ["id": hit.id, "title": album.title]
            if let date = album.releaseDate { entry["release_date"] = date }
            if let type = album.recordType { entry["type"] = type }
            return entry
        }
        return (Self.json(["albums": entries]), false)
    }

    private func albumTracks(_ id: String, _ number: Int) async -> (String, Bool) {
        guard let album = hits[id] else {
            return failure("Этого альбома нет в результатах. Сначала найди его через search_catalog или get_artist_albums")
        }
        async let details = try? DeezerService.shared.album(id: number)
        guard let tracks = try? await DeezerService.shared.albumTracks(id: number, limit: 100) else {
            return failure("Треклист сейчас недоступен")
        }
        let entries: [[String: Any]] = tracks.enumerated().map { offset, track in
            // Экрана трека нет: тап ведёт на альбом с прокруткой к треку, play включает его.
            let hit = SearchHit(
                id: "track-\(track.id)",
                kind: .track,
                title: track.title,
                subtitle: album.subtitle,
                artwork: album.artwork,
                route: .album(EntityRef(
                    id: "dz-\(number)",
                    title: album.title,
                    subtitle: album.subtitle,
                    artwork: album.artwork ?? .asset("mockAlbumCover"),
                    focusTrackID: track.id
                ))
            )
            hits[hit.id] = hit
            return ["id": hit.id, "position": track.trackPosition ?? offset + 1, "title": track.title]
        }
        var result: [String: Any] = ["album": album.title, "tracks": entries]
        if let details = await details {
            if let date = details.releaseDate { result["release_date"] = date }
            if let label = details.label, !label.isEmpty { result["label"] = label }
            if let seconds = details.duration, seconds > 0 { result["duration_min"] = Int((Double(seconds) / 60).rounded()) }
            if let type = details.recordType { result["type"] = type }
        }
        return (Self.json(result), false)
    }

    private func relatedArtists(_ number: Int) async -> (String, Bool) {
        guard let artists = try? await DeezerService.shared.relatedArtists(id: number, limit: Limits.related) else {
            return failure("Похожие исполнители сейчас недоступны")
        }
        return success(register(artists.filter(\.hasPhoto).map(SearchHit.init(artist:))))
    }

    // MARK: Кино

    /// Карточка фильма: сперва то, что уже пришло целиком с выдачей поиска или лежит
    /// в запасе на диске, — без запроса; в сеть Кинопоиска — в пределах лимита на ответ.
    private func movieDetails(_ id: String, _ number: Int) async -> (String, Bool) {
        var movie = MovieDetailsStore.knownMovies.first { $0.id == number && Self.isFull($0) }
        if movie == nil, let pooled = await MoviePool.shared.details(id: number), Self.isFull(pooled) {
            movie = pooled
        }
        if movie == nil {
            guard APIKeysCheck.isKinopoiskConfigured else { return failure("Данные фильма сейчас недоступны") }
            guard movieRequests < Limits.movieRequests else {
                return failure("Лимит данных о фильмах на этот ответ исчерпан. Ответь по тому, что уже есть")
            }
            movieRequests += 1
            movie = try? await KinopoiskService.shared.movie(id: number)
            // Экран этого фильма откроется без нового запроса.
            if let movie { MovieDetailsStore.remember([movie]) }
        }
        guard let movie else { return failure("Данные фильма сейчас недоступны") }
        if hits[id] == nil { hits[id] = SearchHit(movie: movie) }

        var entry: [String: Any] = ["id": id, "title": movie.displayTitle, "type": movie.isSeries == true ? "series" : "movie"]
        if let original = movie.alternativeName, !original.isEmpty, original != movie.displayTitle {
            entry["original_title"] = original
        }
        if let year = movie.year { entry["year"] = year }
        if let countries = movie.countries, !countries.isEmpty { entry["countries"] = countries.map(\.name) }
        if let genres = movie.genres, !genres.isEmpty { entry["genres"] = genres.map(\.name) }
        if let text = movie.description ?? movie.shortDescription, !text.isEmpty {
            entry["description"] = String(text.prefix(Limits.description))
        }
        if let slogan = movie.slogan, !slogan.isEmpty { entry["slogan"] = slogan }
        if let minutes = movie.movieLength ?? movie.seriesLength, minutes > 0 { entry["length_min"] = minutes }
        if let age = movie.ageRating { entry["age_rating"] = age }
        if let rating = Self.rating(movie.rating?.kp) { entry["rating_kinopoisk"] = rating }
        if let rating = Self.rating(movie.rating?.imdb) { entry["rating_imdb"] = rating }
        if let place = movie.top250 { entry["top250_place"] = place }
        let persons = movie.persons ?? []
        let directors = persons.filter { $0.enProfession == "director" }.compactMap(\.displayName)
        if !directors.isEmpty { entry["directors"] = directors }
        let cast: [[String: Any]] = persons.filter { $0.enProfession == "actor" }.prefix(Limits.cast).compactMap { person in
            guard let name = person.displayName else { return nil }
            var actor: [String: Any] = ["name": name]
            if let role = person.description, !role.isEmpty { actor["role"] = role }
            return actor
        }
        if !cast.isEmpty { entry["cast"] = cast }
        let similar: [[String: Any]] = (movie.similarMovies ?? []).prefix(Limits.similar).compactMap { other in
            guard !other.displayTitle.isEmpty else { return nil }
            var item: [String: Any] = ["title": other.displayTitle]
            if let year = other.year { item["year"] = year }
            return item
        }
        if !similar.isEmpty { entry["similar"] = similar }
        return (Self.json(entry), false)
    }

    /// Запись целиком, а не лёгкая для витрины: есть описание или состав.
    private static func isFull(_ movie: KinopoiskMovie) -> Bool {
        !(movie.description ?? "").isEmpty || !(movie.persons ?? []).isEmpty
    }

    /// Рейтинг до десятых; ноль у Кинопоиска — «оценки нет».
    private static func rating(_ value: Double?) -> Double? {
        guard let value, value > 0 else { return nil }
        return (value * 10).rounded() / 10
    }

    /// Фильмография человека в одной профессии — так же, как её собирает экран персоны
    /// (`PersonStore`): поиск персоны по имени, её тайтлы с профессией у каждого, постеры
    /// и рейтинги одной пачкой.
    private func personFilms(name: String, profession: String) async -> (String, Bool) {
        guard APIKeysCheck.isKinopoiskConfigured else { return failure("Фильмография сейчас недоступна") }
        guard personLookups < Limits.personLookups else {
            return failure("Фильмография — одна на ответ. Ответь по тому, что уже есть")
        }
        personLookups += 1
        guard let found = try? await KinopoiskService.shared.searchPersons(query: name) else {
            return failure("Фильмография сейчас недоступна")
        }
        // Однофамильцев несколько, и первый часто без фото: совпадение имени с фото,
        // потом просто совпадение имени.
        let exact = found.filter { Self.sameName($0.name ?? $0.enName ?? "", name) }
        guard let person = exact.first(where: \.hasPhoto) ?? exact.first ?? found.first(where: \.hasPhoto) ?? found.first else {
            return (Self.json(["found": false, "hint": "Человек не нашёлся. Проверь написание имени"]), false)
        }
        guard let details = try? await KinopoiskService.shared.person(id: person.id) else {
            return failure("Фильмография сейчас недоступна")
        }
        var seen = Set<Int>()
        let ids = (details.movies ?? [])
            .filter { $0.enProfession == profession && seen.insert($0.id).inserted }
            .map(\.id)
        let movies = ids.isEmpty ? [] : ((try? await KinopoiskService.shared.moviesBrief(ids: ids)) ?? [])
        let showable = movies.filter { !$0.displayTitle.isEmpty && $0.poster?.url(size: .small) != nil }
        let best = showable
            .sorted { ($0.rating?.kp ?? 0) > ($1.rating?.kp ?? 0) }
            .prefix(Limits.filmography)
            .sorted { ($0.year ?? 0) < ($1.year ?? 0) }
        let films: [[String: Any]] = best.map { movie in
            let hit = SearchHit(movie: movie)
            hits[hit.id] = hit
            var entry: [String: Any] = ["id": hit.id, "title": movie.displayTitle]
            if let original = movie.alternativeName, !original.isEmpty, original != movie.displayTitle {
                entry["original_title"] = original
            }
            if let year = movie.year { entry["year"] = year }
            if let rating = Self.rating(movie.rating?.kp) { entry["rating_kinopoisk"] = rating }
            return entry
        }
        // Карточка самого человека — экран персоны Кинопоиска: спрашивают о режиссёре,
        // а в ответе были только его фильмы (жалоба пользователя 2026-12-28).
        let personName = details.name ?? details.enName ?? name
        let card = profession == "actor"
            ? SearchHit(actor: details.id, name: personName, photo: details.photoURL, isFemale: false)
            : SearchHit(director: details.id, name: personName, photo: details.photoURL)
        hits[card.id] = card
        return (Self.json([
            "id": card.id,
            "name": personName,
            "profession": profession,
            "films_total": showable.count,
            "films": films,
        ]), false)
    }

    private static func sameName(_ lhs: String, _ rhs: String) -> Bool {
        lhs.compare(rhs, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
    }

    // MARK: Книги и Википедия

    private func bookDetails(_ id: String) async -> (String, Bool) {
        guard bookRequests < Limits.bookRequests else {
            return failure("Лимит данных о книгах на этот ответ исчерпан. Ответь по тому, что уже есть")
        }
        bookRequests += 1
        guard let book = try? await BooksService.shared.volume(id: String(id.dropFirst("book-".count))) else {
            return failure("Данные книги сейчас недоступны")
        }
        let info = book.volumeInfo
        var entry: [String: Any] = ["id": id, "title": book.title]
        if let subtitle = info.subtitle, !subtitle.isEmpty { entry["subtitle"] = subtitle }
        if let authors = info.authors, !authors.isEmpty { entry["authors"] = authors }
        if let date = info.publishedDate, !date.isEmpty { entry["published"] = date }
        if let publisher = info.publisher, !publisher.isEmpty { entry["publisher"] = publisher }
        if let pages = info.pageCount, pages > 0 { entry["pages"] = pages }
        if let categories = info.categories, !categories.isEmpty { entry["categories"] = categories }
        if let language = info.language, !language.isEmpty { entry["language"] = language }
        if let text = info.description.map(Self.plainText), !text.isEmpty {
            entry["description"] = String(text.prefix(Limits.description))
        }
        return (Self.json(entry), false)
    }

    /// Аннотация Google Books приходит с HTML: теги и сущности модели не нужны.
    private static func plainText(_ html: String) -> String {
        var text = html.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        for (entity, symbol) in ["&nbsp;": " ", "&quot;": "\"", "&#39;": "'", "&amp;": "&", "&lt;": "<", "&gt;": ">"] {
            text = text.replacingOccurrences(of: entity, with: symbol)
        }
        return text
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func wikiArticle(_ query: String, lang: String) async -> (String, Bool) {
        guard wikiArticles < Limits.wikiArticles else {
            return failure("Лимит статей Википедии на этот ответ исчерпан. Ответь по тому, что уже есть")
        }
        wikiArticles += 1
        let language = WikipediaArticles.Language(rawValue: lang) ?? .ru
        guard let article = await WikipediaArticles.shared.article(matching: query, language: language) else {
            return (Self.json(["found": false, "hint": "Статья не нашлась. Попробуй другое название или другой язык"]), false)
        }
        return (Self.json([
            "title": article.title,
            "lang": article.language.rawValue,
            "text": article.text,
            "truncated": article.isTruncated,
        ]), false)
    }

    /// Карточка альбома из дискографии: исполнителя Deezer там не повторяет — берём
    /// найденного.
    private func albumHit(_ album: DeezerAlbumBrief, artist: String) -> SearchHit {
        let hit = SearchHit(album: album)
        guard hit.subtitle.isEmpty, !artist.isEmpty else { return hit }
        return SearchHit(
            id: hit.id,
            kind: .album,
            title: album.title,
            subtitle: artist,
            artwork: hit.artwork,
            route: .album(EntityRef(
                id: "dz-\(album.id)",
                title: album.title,
                subtitle: artist,
                artwork: hit.artwork ?? .asset("mockAlbumCover")
            ))
        )
    }

    // MARK: Реестр

    /// Запомнить найденное и описать его модели. Сюда же приходят карточки прежних ходов:
    /// выдача простого запроса идёт мимо инструментов, а сослаться на неё тоже можно.
    func register(_ found: [SearchHit]) -> [[String: Any]] {
        found.map { hit in
            hits[hit.id] = hit
            var entry: [String: Any] = ["id": hit.id, "kind": Self.kindName(hit.kind), "title": hit.title]
            if !hit.subtitle.isEmpty { entry["by"] = hit.subtitle }
            return entry
        }
    }

    private static func kindName(_ kind: SearchHit.Kind) -> String {
        switch kind {
        case .track: "track"
        case .album: "album"
        case .artist: "artist"
        case .playlist: "playlist"
        case .movie: "movie"
        case .book: "book"
        case .director: "director"
        case .writer: "writer"
        case .actor: "actor"
        case .series, .serial, .shelf, .station: "other"
        }
    }

    /// Блоки модели → блоки ленты. Карточка без записи в реестре пропускается; блок,
    /// от которого ничего не осталось, — тоже.
    func resolve(_ wires: [AnswerWire]) -> [AnswerBlock] {
        wires.compactMap { wire in
            switch wire {
            case .text(let text):
                return .text(text)
            case .heading(let title):
                return .heading(title)
            case .item(let id):
                return hits[id].map(AnswerBlock.item)
            case .carousel(let title, let ids):
                var seen: Set<String> = []
                let found = ids.compactMap { hits[$0] }.filter { seen.insert($0.id).inserted }
                // Карусель — одного раздела: по первому айтему.
                guard let kind = found.first?.kind.domain else { return nil }
                return .carousel(kind: kind, title: title, hits: found.filter { $0.kind.domain == kind })
            case .tracks(let items):
                let tracks = items.compactMap { item -> AnswerTrack? in
                    guard let hit = hits[item.id], hit.kind == .track else { return nil }
                    return AnswerTrack(hit: hit, note: item.note)
                }
                return tracks.isEmpty ? nil : .tracks(tracks)
            case .suggestions(let options):
                return .suggestions(Array(options.prefix(3)))
            case .notice(let text):
                return .notice(text)
            }
        }
    }

    // MARK: Служебное

    private func success(_ entries: [[String: Any]]) -> (String, Bool) {
        (Self.json(["results": entries]), false)
    }

    private func failure(_ message: String) -> (String, Bool) {
        (message, true)
    }

    private static func number(in id: String, prefix: String) -> Int? {
        id.hasPrefix(prefix) ? Int(id.dropFirst(prefix.count)) : nil
    }

    static func json(_ object: Any) -> String {
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]),
              let text = String(data: data, encoding: .utf8)
        else { return "{}" }
        return text
    }
}
