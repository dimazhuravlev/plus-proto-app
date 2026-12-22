import SwiftUI

/// Запись коллекции «Моё» — фильм, книга, трек, исполнитель, альбом или плейлист.
///
/// Одна запись на сущность: «Любимое» и «Скачанное» — её отметки с датами, а не два
/// отдельных списка. Сняты обе — записи нет. Новые поля — только опциональные:
/// коллекция лежит на диске, и запись, сделанная до них, обязана читаться.
struct CollectionItem: Codable, Identifiable, Equatable {
    enum Kind: String, Codable, CaseIterable {
        case movie, book, track, artist, album, playlist

        /// Заголовок секции коллекции и экрана полного списка.
        var title: String {
            switch self {
            case .movie: "Кино"
            case .book: "Книги"
            case .track: "Треки"
            case .artist: "Исполнители"
            case .album: "Альбомы"
            case .playlist: "Плейлисты"
            }
        }
    }

    /// `<вид>:<ключ>` — ключ сущности в своём сервисе: id маршрута (`kp-…`, `gb-…`,
    /// `dz-…`); у трека — id трека Deezer, если его можно вынуть из id плеера
    /// (`CollectionItem.trackKey`), у плейлиста — id плеера.
    let id: String
    let kind: Kind
    var title: String
    /// Год у фильма, автор у книги, исполнитель у трека и альбома, владелец у плейлиста;
    /// у исполнителя пусто.
    var subtitle: String
    var artwork: ArtworkSource?
    /// Куда ведёт тап: экран фильма, книги, альбома, исполнителя. У трека — его альбом
    /// (переход из меню строки), тап по треку включает музыку.
    var route: EntityRoute?
    /// Что играет тап по треку или плейлисту.
    var playable: MusicNowPlaying?
    /// Пропорции обложки книги — ширина книги в проекции.
    var aspect: CGFloat?
    var isExplicit: Bool?
    var favoritedAt: Date?
    var downloadedAt: Date?
    /// Горизонтальный кадр фильма и сериала — карточки и строки «Скачанного кино»
    /// (`PPMovieCard`, 2026-10-20). У остальных видов нет.
    var still: ArtworkSource?
    /// Хронометраж фильма — оценка размера скачанного (`DownloadSize`).
    var runtime: TimeInterval?
    /// Сериал: «Скачать» качает серии, а не тайтл целиком (решение пользователя 2026-10-20).
    var isSeries: Bool?
    /// Скачанные серии сериала. Опустели — сериал уходит из «Скачанного».
    var episodes: [DownloadedEpisode]?

    /// Id Кинопоиска у фильма и сериала.
    var kinopoiskID: Int? { route?.ref.kinopoiskID }

    func date(on shelf: CollectionStore.Shelf) -> Date? {
        switch shelf {
        case .favorites: favoritedAt
        case .downloads: downloadedAt
        }
    }

    /// Свежее описание той же сущности — с нового места, откуда её отметили: название
    /// и обложка могли уточниться (экран деталей знает больше, чем карточка). Пустое
    /// новое значение старое не затирает.
    mutating func refresh(from fresh: CollectionItem) {
        if !fresh.title.isEmpty { title = fresh.title }
        if !fresh.subtitle.isEmpty { subtitle = fresh.subtitle }
        // Артист без фото приходит пустым ассетом `.asset("")` — он не затирает имеющееся фото.
        if let freshArtwork = fresh.artwork, !freshArtwork.isEmptyAsset { artwork = freshArtwork }
        route = fresh.route ?? route
        playable = fresh.playable ?? playable
        aspect = fresh.aspect ?? aspect
        isExplicit = fresh.isExplicit ?? isExplicit
        still = fresh.still ?? still
        runtime = fresh.runtime ?? runtime
        isSeries = fresh.isSeries ?? isSeries
        // Серии свежая запись не несёт — их пишет только `toggleEpisode`.
    }
}

// MARK: - Записи из мест, где их отмечают

extension CollectionItem {
    /// Фильм — постером: карусель коллекции стоит на 2:3. Нет постера — обложка,
    /// с которой экран открыли.
    /// Кадр и хронометраж — карточке «Скачанного кино»; их знает экран тайтла.
    static func movie(
        _ ref: EntityRef,
        poster: ArtworkSource?,
        year: String?,
        still: ArtworkSource? = nil,
        runtime: TimeInterval? = nil,
        isSeries: Bool? = nil
    ) -> CollectionItem {
        let artwork = kinopoiskPoster(poster ?? ref.artwork)
        return CollectionItem(
            id: "movie:\(ref.id)",
            kind: .movie,
            title: ref.title,
            subtitle: year ?? "",
            artwork: artwork,
            route: .movie(EntityRef(id: ref.id, title: ref.title, subtitle: "", artwork: artwork)),
            still: still,
            runtime: runtime,
            isSeries: isSeries
        )
    }

    static func book(_ ref: EntityRef, aspect: CGFloat?) -> CollectionItem {
        CollectionItem(
            id: "book:\(ref.id)",
            kind: .book,
            title: ref.title,
            subtitle: ref.subtitle,
            artwork: ref.artwork,
            route: .book(ref),
            aspect: aspect
        )
    }

    /// Аудиокнига выдачи поиска — своя запись, отдельно от книги (решение пользователя
    /// 2026-10-31): вид «Книги», обложка квадратная, маршрут — экран альбома Deezer
    /// с главами (у прежних моков маршрута нет).
    static func audiobook(_ hit: SearchHit) -> CollectionItem {
        CollectionItem(
            id: "book:\(hit.id)",
            kind: .book,
            title: hit.title,
            subtitle: hit.subtitle,
            artwork: hit.artwork,
            route: hit.route,
            aspect: hit.artworkAspect
        )
    }

    /// Аудиокнига (`audiobook(_:)`): в каруселях книг — квадрат, а не книга (`AudiobookFigure`).
    var isAudiobook: Bool {
        kind == .book && id.hasPrefix("book:" + SearchHit.audiobookPrefix)
    }

    static func album(_ ref: EntityRef, isExplicit: Bool? = nil) -> CollectionItem {
        CollectionItem(
            id: "album:\(ref.id)",
            kind: .album,
            title: ref.title,
            subtitle: ref.subtitle,
            artwork: ref.artwork,
            route: .album(ref),
            isExplicit: isExplicit
        )
    }

    static func artist(_ ref: EntityRef) -> CollectionItem {
        CollectionItem(
            id: "artist:\(ref.id)",
            kind: .artist,
            title: ref.title,
            subtitle: "",
            artwork: ref.artwork,
            route: .artist(ref)
        )
    }

    static func track(_ music: MusicNowPlaying, album: EntityRoute? = nil) -> CollectionItem {
        CollectionItem(
            id: "track:\(trackKey(music.id))",
            kind: .track,
            title: music.title,
            subtitle: music.artist,
            artwork: music.cover,
            route: album,
            playable: music,
            isExplicit: music.isExplicit
        )
    }

    static func playlist(id: String, title: String, owner: String, cover: ArtworkSource?) -> CollectionItem {
        CollectionItem(
            id: "playlist:\(id)",
            kind: .playlist,
            title: title,
            subtitle: owner,
            artwork: cover,
            route: playlistRoute(id: id, title: title, owner: owner, cover: cover),
            playable: MusicNowPlaying(id: id, cover: cover ?? .asset("mockAlbumCover"), title: title, artist: owner)
        )
    }

    /// Экран плейлиста (2026-10-05) по id выдачи `playlist-<id Deezer>`: тап по плейлисту
    /// коллекции открывает его, как альбом, а не включает музыку сразу.
    static func playlistRoute(id: String, title: String, owner: String, cover: ArtworkSource?) -> EntityRoute? {
        guard id.hasPrefix("playlist-") else { return nil }
        // Свой плейлист (`MyPlaylists`) — `playlist-own-<slug>`, экран по `own-<slug>`.
        let tail = String(id.dropFirst("playlist-".count))
        if MyPlaylists.playlist(entityID: tail) != nil {
            return .playlist(EntityRef(id: tail, title: title, subtitle: owner, artwork: cover ?? .asset("")))
        }
        guard let deezerID = Int(tail) else { return nil }
        return .playlist(EntityRef(id: "dz-\(deezerID)", title: title, subtitle: owner, artwork: cover ?? .asset("")))
    }

    /// Плейлист, сохранённый до экрана плейлиста, — с переходом на него.
    func repairingPlaylistRoute() -> CollectionItem {
        guard kind == .playlist, route == nil else { return self }
        var item = self
        item.route = Self.playlistRoute(
            id: String(id.dropFirst("playlist:".count)),
            title: title,
            owner: subtitle,
            cover: artwork
        )
        return item
    }

    /// Постер с Яндекс-CDN — пресетом 300x450: карточке 86 на ×3 его хватает, а голый
    /// хвост размера (`…/600`) CDN не отдаёт вовсе — так легли первые стартовые постеры.
    static func kinopoiskPoster(_ source: ArtworkSource) -> ArtworkSource {
        guard case .remote(let url, let fallback) = source,
              url.host == "avatars.mds.yandex.net",
              let resized = URL(string: KinopoiskImage.resized(url.absoluteString, to: .small))
        else { return source }
        return .remote(resized, fallback: fallback)
    }

    /// Запись, сохранённая до правки постеров, — с рабочей ссылкой.
    func repairingPoster() -> CollectionItem {
        guard kind == .movie, let artwork else { return self }
        var item = self
        let poster = Self.kinopoiskPoster(artwork)
        item.artwork = poster
        if case .movie(let ref)? = route {
            item.route = .movie(EntityRef(id: ref.id, title: ref.title, subtitle: ref.subtitle, artwork: poster))
        }
        return item
    }

    /// Ключ трека — один на трек Deezer, откуда бы его ни включили: выдача поиска
    /// зовёт его `track-<id>`, экран альбома — `dz-<альбом>-t<id>`. Иначе один и тот
    /// же трек, отмеченный из двух мест, лёг бы в коллекцию дважды, а сердце
    /// мини-плеера его бы не узнавало.
    static func trackKey(_ playerID: String) -> String {
        if playerID.hasPrefix("track-"), let id = Int(playerID.dropFirst("track-".count)) {
            return "dz-\(id)"
        }
        if playerID.hasPrefix("dz-"), let marker = playerID.range(of: "-t", options: .backwards),
           let id = Int(playerID[marker.upperBound...]) {
            return "dz-\(id)"
        }
        return playerID
    }

    /// Строка выдачи поиска. Персоны (режиссёр, писатель) в коллекцию не ложатся —
    /// у неё нет для них полки.
    init?(hit: SearchHit) {
        switch hit.kind {
        case .movie:
            guard case .movie(let ref)? = hit.route else { return nil }
            self = .movie(ref, poster: hit.artwork, year: hit.subtitle)
        case .book:
            if hit.isAudiobook == true {
                self = .audiobook(hit)
                return
            }
            guard case .book(let ref)? = hit.route else { return nil }
            self = .book(ref, aspect: hit.artworkAspect)
        case .album:
            guard case .album(let ref)? = hit.route else { return nil }
            self = .album(ref)
        case .artist:
            guard case .artist(let ref)? = hit.route else { return nil }
            self = .artist(ref)
        case .track:
            // Альбом — без прокрутки к треку: она только у тапа по треку в выдаче поиска.
            var album = hit.route
            if case .album(var ref)? = album {
                ref.focusTrackID = nil
                album = .album(ref)
            }
            self = .track(MusicNowPlaying(hit: hit), album: album)
        case .playlist:
            self = .playlist(id: hit.id, title: hit.title, owner: hit.subtitle, cover: hit.artwork)
        // Серия, сериал и полка выдачи — моки без экрана (`SearchHit.Kind.series`):
        // места в коллекции у них нет, «+» у них свой, локальный.
        // Станция «Моей волны» — тоже: в коллекцию её не добавляют.
        case .director, .writer, .actor, .series, .serial, .shelf, .station:
            return nil
        }
    }
}

// MARK: - Событие добавления

/// Событие «сущность добавлена в Моё» — лайк, «Позже» или скачивание.
struct CollectionAddition: Identifiable, Equatable {
    enum Reason { case favorite, download }

    let id = UUID()
    let item: CollectionItem
    let reason: Reason
}

// MARK: - Хранилище

/// Коллекция «Моё» — общая для кино, книг и музыки (задача пользователя 2026-10-04,
/// макет `2351:17327`): «Любимое» — всё, что отмечено «нравится» или «позже»,
/// «Скачанное» — всё, что скачано. Отмечают её отовсюду: сердца экранов сущностей,
/// мини-плеера и строк выдачи, «Позже» и «Скачать» тайтла, «Скачать» альбома и книги.
///
/// Одна на приложение (`shared`): мини-плеер отмечает трек из `ActionBarState`, у которого
/// своего окружения нет. Экраны берут её из окружения — его раздаёт корень.
///
/// Лежит на диске (`UserDefaults`, JSON), как история просмотра. Первый запуск получает
/// стартовый набор (`CollectionSeeds`): коллекция в тестах не пустая.
@MainActor
@Observable
final class CollectionStore {
    static let shared = CollectionStore()

    /// Последнее «добавлено в Моё» — лайк, «Позже» или скачивание. Пишется на каждый переход
    /// «не было отметки → есть»; читает таб «Моё».
    private(set) var lastAddition: CollectionAddition?

    /// Полки коллекции — табы её навигации.
    enum Shelf: Int, CaseIterable {
        case favorites, downloads

        var title: String {
            switch self {
            case .favorites: "Любимое"
            case .downloads: "Скачанное"
            }
        }
    }

    /// Свежие отметки — первыми.
    private(set) var items: [CollectionItem] = [] {
        didSet { persist() }
    }

    private static let storageKey = "collection"
    private static let seriesSeededKey = "collectionSeriesSeeded"
    private static let downloadedTracksSeededKey = "collectionDownloadedTracksSeeded"

    /// Порядок блоков (видов) на каждой полке — его задаёт пользователь драг-н-дропом
    /// в режиме редактирования «Моего». Свой у каждой полки, ключ — `Shelf.rawValue`.
    /// Лежит отдельным ключом `collectionKindsOrder.<полка>`: массив `Kind.rawValue`.
    private var kindsOrders: [Int: [CollectionItem.Kind]] = [:]

    private static func kindsOrderKey(_ shelf: Shelf) -> String {
        "collectionKindsOrder.\(shelf.rawValue)"
    }

    private init() {
        #if DEBUG
        // `-debugResetCollection 1` — начать со стартового набора.
        if UserDefaults.standard.bool(forKey: "debugResetCollection") {
            UserDefaults.standard.removeObject(forKey: Self.storageKey)
            for shelf in Shelf.allCases {
                UserDefaults.standard.removeObject(forKey: Self.kindsOrderKey(shelf))
            }
            UserDefaults.standard.removeObject(forKey: Self.seriesSeededKey)
            UserDefaults.standard.removeObject(forKey: Self.downloadedTracksSeededKey)
        }
        #endif
        for shelf in Shelf.allCases {
            let raw = UserDefaults.standard.stringArray(forKey: Self.kindsOrderKey(shelf)) ?? []
            kindsOrders[shelf.rawValue] = raw.compactMap(CollectionItem.Kind.init(rawValue:))
        }
        if let data = UserDefaults.standard.data(forKey: Self.storageKey),
           let saved = try? JSONDecoder().decode([CollectionItem].self, from: data) {
            var list = saved.map { CollectionSeeds.backfill($0.repairingPoster().repairingPlaylistRoute()) }
            // Скачанный сериал стартового набора — и коллекциям, собранным до серий
            // (2026-10-20): иначе «Скачанное» не показало бы, как выглядит сериал.
            // Один раз: удалённый пользователем сериал не возвращается.
            if !UserDefaults.standard.bool(forKey: Self.seriesSeededKey) {
                if !list.contains(where: { $0.id == CollectionSeeds.downloadedSeries.id }) {
                    list.insert(CollectionSeeds.downloadedSeries, at: 0)
                }
                UserDefaults.standard.set(true, forKey: Self.seriesSeededKey)
            }
            // 30 скачанных треков стартового набора — и собранным раньше коллекциям
            // (2026-10-21). Один раз; уже лежащие треки не трогаем.
            if !UserDefaults.standard.bool(forKey: Self.downloadedTracksSeededKey) {
                let known = Set(list.map(\.id))
                list += CollectionSeeds.downloadedTrackItems(now: .now).filter { !known.contains($0.id) }
                UserDefaults.standard.set(true, forKey: Self.downloadedTracksSeededKey)
            }
            items = list
            persist()
        } else {
            UserDefaults.standard.set(true, forKey: Self.seriesSeededKey)
            UserDefaults.standard.set(true, forKey: Self.downloadedTracksSeededKey)
            items = CollectionSeeds.items(now: .now)
            // Наблюдатель свойства в инициализаторе молчит — пишем сами: даты стартового
            // набора должны пережить перезапуск, иначе порядок пересобирался бы.
            persist()
        }
    }

    // MARK: Чтение

    func item(_ id: String) -> CollectionItem? {
        items.first { $0.id == id }
    }

    func isFavorite(_ id: String) -> Bool {
        item(id)?.favoritedAt != nil
    }

    func isDownloaded(_ id: String) -> Bool {
        item(id)?.downloadedAt != nil
    }

    func isEpisodeDownloaded(_ seriesID: String, _ episodeID: SeriesEpisode.ID) -> Bool {
        item(seriesID)?.episodes?.contains { $0.id == episodeID } ?? false
    }

    /// Полка одного вида — свежие сверху.
    func items(_ kind: CollectionItem.Kind, on shelf: Shelf) -> [CollectionItem] {
        items
            .compactMap { item in item.date(on: shelf).map { (item, $0) } }
            .filter { $0.0.kind == kind }
            .sorted { $0.1 > $1.1 }
            .map(\.0)
    }

    // MARK: Порядок блоков

    /// Порядок видов на полке: сохранённый, а виды, которых в нём нет, — в конце
    /// в порядке `Kind.allCases`. Всегда полный список; пустые виды экран отфильтрует сам.
    func kindsOrder(on shelf: Shelf) -> [CollectionItem.Kind] {
        let saved = kindsOrders[shelf.rawValue] ?? []
        return saved + CollectionItem.Kind.allCases.filter { !saved.contains($0) }
    }

    func setKindsOrder(_ order: [CollectionItem.Kind], on shelf: Shelf) {
        var seen = Set<CollectionItem.Kind>()
        let unique = order.filter { seen.insert($0).inserted }
        kindsOrders[shelf.rawValue] = unique
        UserDefaults.standard.set(unique.map(\.rawValue), forKey: Self.kindsOrderKey(shelf))
    }

    // MARK: Отметки

    /// Сердце строки выдачи. `nil` — такую строку коллекция не хранит (персоны).
    func isFavorite(hit: SearchHit) -> Bool? {
        CollectionItem(hit: hit).map { isFavorite($0.id) }
    }

    /// Отметить строку выдачи. `false` — коллекция её не хранит.
    @discardableResult
    func toggleFavorite(hit: SearchHit) -> Bool {
        guard let item = CollectionItem(hit: hit) else { return false }
        toggleFavorite(item)
        return true
    }

    func toggleFavorite(_ item: CollectionItem) {
        setFavorite(item, !isFavorite(item.id))
    }

    func toggleDownload(_ item: CollectionItem) {
        setDownloaded(item, !isDownloaded(item.id))
    }

    func setFavorite(_ item: CollectionItem, _ isOn: Bool) {
        update(item) { $0.favoritedAt = isOn ? .now : nil }
    }

    func setDownloaded(_ item: CollectionItem, _ isOn: Bool) {
        update(item) { record in
            record.downloadedAt = isOn ? .now : nil
            // Сериал целиком не качается: «Скачать» из меню — первая серия, «Удалить» —
            // все серии разом.
            if record.isSeries == true {
                record.episodes = isOn ? [Self.firstEpisode(of: record)] : []
            }
        }
    }

    /// Скачать серию или удалить её. Сериал лежит в «Скачанном», пока скачана хоть
    /// одна серия; дата на полке — последней скачанной.
    func toggleEpisode(_ series: CollectionItem, _ episode: SeriesEpisode, still: ArtworkSource?) {
        let isOn = !isEpisodeDownloaded(series.id, episode.id)
        update(series) { record in
            var list = record.episodes ?? []
            list.removeAll { $0.id == episode.id }
            if isOn {
                list.append(DownloadedEpisode(episode: episode, still: still, downloadedAt: .now))
            }
            record.isSeries = true
            record.episodes = list
            record.downloadedAt = list.map(\.downloadedAt).max()
        }
    }

    /// Первая серия сериала — какую знает каталог серий, иначе номер без названия.
    private static func firstEpisode(of series: CollectionItem) -> DownloadedEpisode {
        let known = series.kinopoiskID.flatMap { SeriesCatalog.shared.info($0)?.episodes.first }
        let episode = known ?? SeriesEpisode(season: 1, number: 1)
        return DownloadedEpisode(
            episode: episode,
            still: episode.still.map { ArtworkSource.remote($0) } ?? series.still,
            downloadedAt: .now
        )
    }

    /// Кадр и хронометраж скачанных фильмов, которые скачали до того, как их стали
    /// хранить, — из дискового пула Кинопоиска, без запросов. Нет в пуле — карточка
    /// остаётся с постером. Сериал, скачанный целиком до серий (2026-10-20), становится
    /// скачанной первой серией: «Скачать» тогда и качало её.
    func backfillDownloadStills() async {
        let pending = items.filter {
            $0.kind == .movie && $0.downloadedAt != nil && ($0.still == nil || ($0.runtime == nil && $0.isSeries == nil))
        }
        for item in pending {
            guard let id = item.kinopoiskID else { continue }
            let still = await MoviePool.shared.stills(for: id).first?.url(size: .huge)
            let details = await MoviePool.shared.details(id: id)
            guard let index = items.firstIndex(where: { $0.id == item.id }) else { continue }
            var record = items[index]
            if record.still == nil, let still { record.still = .remote(still) }
            if record.isSeries == nil, let details {
                record.isSeries = details.isSeries == true
                if details.isSeries == true, record.episodes == nil {
                    record.episodes = [DownloadedEpisode(
                        episode: SeriesEpisode(season: 1, number: 1),
                        still: record.still,
                        downloadedAt: record.downloadedAt ?? .now
                    )]
                }
            }
            if record.runtime == nil, record.isSeries != true, let length = details?.movieLength, length > 0 {
                record.runtime = TimeInterval(length * 60)
            }
            items[index] = record
        }
    }

    /// Отметить сущность или снять отметку. Отмеченная поднимается наверх; без отметок
    /// запись уходит из коллекции.
    private func update(_ item: CollectionItem, _ change: (inout CollectionItem) -> Void) {
        var list = items
        var record = item
        var wasFavorite = false
        var wasDownloaded = false
        if let index = list.firstIndex(where: { $0.id == item.id }) {
            record = list.remove(at: index)
            record.refresh(from: item)
            wasFavorite = record.favoritedAt != nil
            wasDownloaded = record.downloadedAt != nil
        }
        change(&record)
        // Отметка появилась (было пусто, стало с датой) — это событие «добавлено в Моё».
        // Снятие отметки событием не считается.
        let becameFavorite = !wasFavorite && record.favoritedAt != nil
        let becameDownloaded = !wasDownloaded && record.downloadedAt != nil
        if becameFavorite || becameDownloaded {
            lastAddition = CollectionAddition(item: record, reason: becameFavorite ? .favorite : .download)
        }
        // Тост — только на «нравится» и «Позже»; скачивание тихое.
        if becameFavorite {
            // Артист — круглая аватарка (без фото — тост без графики: нет данных — нет элемента),
            // фильм и книга — прямоугольная обложка с наклоном, остальное — квадратная обложка с наклоном.
            var graphic = ToastGraphic.none
            if let artwork = record.artwork {
                switch record.kind {
                case .artist: if !artwork.isEmptyAsset { graphic = .avatar(artwork) }
                case .movie: graphic = .poster(artwork)
                case .book: graphic = .book(artwork)
                case .track, .album, .playlist: graphic = .cover(artwork)
                }
            }
            ToastCenter.shared.show(title: ToastCopy.randomAdded(), graphic: graphic, action: .openCollection)
        }
        if record.favoritedAt != nil || record.downloadedAt != nil {
            list.insert(record, at: 0)
        }
        items = list
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(items) else { return }
        UserDefaults.standard.set(data, forKey: Self.storageKey)
    }
}

// MARK: - Подписи

enum CollectionCopy {
    /// «1 трек», «3 трека», «274 трека», «11 треков» — русские формы числа.
    static func tracks(_ count: Int) -> String {
        "\(count) \(plural(count, one: "трек", few: "трека", many: "треков"))"
    }

    static func plural(_ count: Int, one: String, few: String, many: String) -> String {
        let tens = count % 100
        let units = count % 10
        if (11...14).contains(tens) { return many }
        if units == 1 { return one }
        if (2...4).contains(units) { return few }
        return many
    }
}

private extension ArtworkSource {
    /// Артист без фото: пустой ассет вместо картинки (`.asset("")`).
    var isEmptyAsset: Bool {
        if case .asset(let name) = self { return name.isEmpty }
        return false
    }
}
