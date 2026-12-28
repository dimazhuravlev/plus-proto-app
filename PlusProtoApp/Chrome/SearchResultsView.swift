import SwiftUI

/// Выдача кросс-сервисного поиска — карусели по макету `2118:17378`: секция на домен,
/// внутри горизонтальная лента карточек.
///
/// Карточек два вида, и это не украшательство, а форма самого контента: у музыки
/// обложка квадратная (у исполнителя — круглая), у кино и книг постер 2:3. Ширина
/// колонки одна на оба вида — 109, поэтому ленты разных секций стоят по одной сетке.
///
/// Слой живёт **между затемнением и action bar**: расфокусивающий тап по затемнению
/// остаётся рабочим вокруг выдачи, а бар с полем ввода рисуется поверх и не перекрыт.
///
/// Пока запрос пуст, на месте выдачи — нулевое состояние: карусель
/// «Искали недавно» (`SearchRecents`, макет `2118:17378`), а пока истории нет —
/// три карусели рекомендаций (`SearchDiscovery`).
struct SearchResultsView: View {
    /// Показывать ли слой. Считает корень: признак шире клавиатуры — поиск остаётся
    /// на экране и пока пользователь возвращается из открытой карточки
    /// (см. `AppRootView.isSearchShown`).
    let isShown: Bool
    @Environment(SearchState.self) private var search
    @Environment(AppNavigationState.self) private var navigation
    @Environment(ActionBarState.self) private var actionBar
    @Environment(KeyboardObserver.self) private var keyboard
    @Environment(\.stackZoomNamespace) private var zoom
    /// Каталоги витрин — данные пустого нулевого состояния (`SearchDiscovery`).
    @Environment(CinemaCatalog.self) private var cinema
    @Environment(MusicHomeCatalog.self) private var music
    @Environment(BooksHomeCatalog.self) private var books
    /// Вид выдачи — карусели или сетка; переключается в дебаг-меню профиля.
    @AppStorage(SearchResultsStyle.storageKey) private var resultsStyle: SearchResultsStyle = SearchResultsStyle.defaultStyle
    /// Таскалка на месте пустого нулевого состояния — тумблер дебаг-меню (`TaskalkaDebug`).
    @AppStorage(TaskalkaDebug.enabledKey) private var isTaskalkaEnabled = false
    /// Агентский поиск — режим поля «Алиса»: на месте выдачи лента чата (`SearchChatView`).
    @AppStorage(SearchFieldMode.storageKey) private var fieldMode = SearchFieldMode.defaultMode

    /// Что в слое — выдача или «Искали недавно». Следует за запросом, пока поиск
    /// открыт; на закрытии замирает: «Назад» стирает запрос тем же движением, что
    /// гасит слой, и на гаснущей выдаче на миг проявлялась бы лента «Искали недавно».
    @State private var showsResults = false
    /// Нулевое состояние — пустое (`SearchDiscovery`): истории ещё нет или её удалили.
    /// Своё состояние, а не прямое `!search.hasHistory`: удаление истории идёт без
    /// анимации (сетка гаснет сама, `SearchRecentsMosaicView.clearHistory`), а смене
    /// списков нужна своя — последовательная, как у «Искали недавно» ↔ выдача.
    @State private var showsDiscovery = false
    /// Лента «Искали недавно» гаснет перед удалением истории (`clearSearchHistoryFading`).
    @State private var recentsOpacity: Double = 1

    #if DEBUG
    @MainActor private static var didDebugTapHit = false
    @MainActor private static var didDebugExpand = false
    @MainActor private static var didDebugHistory = false
    #endif

    /// Переход в полную выдачу раздела и обратно — как пуш: раздел въезжает справа,
    /// обзор отъезжает влево и гаснет. Кривая — iOS-шторка: быстрый старт, долгое
    /// торможение, ни один край не дёргается.
    private enum SectionMotion {
        static let push: Animation = .timingCurve(0.32, 0.72, 0, 1, duration: 0.4)
        /// Обзор гаснет быстрее, чем въезжает раздел: иначе скелетон раздела 0.4s
        /// лежал поверх ещё видимых обложек обзора и казался ярче каруселей
        /// (жалоба пользователя 2026-10-03, поймано на записи).
        static let overviewFade: Animation = .easeOut(duration: 0.15)
        /// На сколько отъезжает обзор: намёк на глубину, а не полный уезд.
        static let overviewShift: CGFloat = 80
    }

    /// Смена «Искали недавно» ↔ выдача на первом символе запроса и обратно (крестом,
    /// стиранием) — почти последовательно: уходящее гаснет за 300 мс, приходящее
    /// проявляется за 300 мс, стартуя к концу ухода. Обе стоят в одном месте под
    /// статус-баром, и полным кроссфейдом две ленты лежали бы друг на друге. Было
    /// 120 + 200 мс — «плавнее, медленнее» (правка пользователя 2026-10-03); числа —
    /// как у смены списков по фильтрам, которую пользователь уже принял.
    private enum RecentsMotion {
        static let disappear: Animation = .easeInOut(duration: 0.3)
        /// Старт за 50 мс до конца ухода: на ease-in-out обе прозрачности там почти
        /// нулевые, и между лентами нет пустого кадра.
        static let appear: Animation = .easeInOut(duration: 0.3).delay(0.25)
        static var swap: AnyTransition {
            .asymmetric(
                insertion: .opacity.animation(appear),
                removal: .opacity.animation(disappear)
            )
        }
    }

    /// Появление слоя у сетки. Сетка встаёт на весь экран, а блюр затемнения
    /// не анимируется: он включается, только когда затемнение доехало (`SearchOverlay`).
    /// Проявляясь той же кривой, сетка ~0.1 с лежала поверх ещё резкой витрины и читалась
    /// появившейся раньше экрана поиска (правка пользователя 2026-10-05, замер записи).
    /// Старт на 150 мс позже — сетка проявляется, когда фон уже размыт. Карусели так
    /// и остались: их узкую ленту наверху опережение не выдаёт.
    private enum LayerMotion {
        static let mosaicAppear: Animation = SearchOverlayConfig.fade.delay(0.15)
    }

    /// Габариты, которые зависят от размера карточек выдачи. Хранит числа макета на 402;
    /// ширина карточки и высоты обложек идут от ширины экрана (правило 4 CLAUDE.md):
    /// целых карточек столько же, сколько на 402, торчащий край следующей — тот же,
    /// карточка растёт, а высоты обложек — тем же масштабом.
    private struct CardMetrics {
        /// Ширина колонки карусели на 402
        let designCard: CGFloat
        /// Целых карточек на 402
        let whole: Int
        /// Собственное поле секции по вертикали
        let sectionVertical: CGFloat
        /// Правое поле подписи у постеров и книг; у квадратов оно всегда 8
        let posterLabelTrailing: CGFloat

        /// Прежний размер — макеты `2118:17378` (карусели) и `2311:25096` (книги):
        /// три карточки целиком и четвёртая из-под края. Поле секции 2 вместо
        /// макетных 8 — правка пользователя 2026-08-25.
        static let regular = CardMetrics(
            designCard: 109,
            whole: 3,
            sectionVertical: 2,
            posterLabelTrailing: 8
        )
        /// Small — макет `2385:33949`: четыре карточки целиком и пятая из-под края
        /// (шаг 94 на экране 402). Секции стоят вплотную, подпись постера и книги —
        /// во всю ширину карточки: так в макете.
        static let small = CardMetrics(
            designCard: 86,
            whole: 4,
            sectionVertical: 0,
            posterLabelTrailing: 0
        )

        /// Карусель выдачи: поле слева, зазор между карточками — общие для обоих размеров.
        var fit: CarouselFit {
            CarouselFit(designCard: designCard, whole: whole, side: Layout.side, gap: Layout.cardGap)
        }

        /// Ширина колонки карусели на текущей ширине экрана
        @MainActor
        var card: CGFloat { fit.cardWidth }

        /// Карточек в скелетоне: видимые целиком и та, что торчит из-под края
        var skeletonCards: Int { whole + 1 }
    }

    private enum Layout {
        /// Размер карточек выдачи — small (правка пользователя 2026-10-03, макет
        /// `2385:33949`). Прежний остаётся `CardMetrics.regular`.
        static let size = CardMetrics.small
        /// Ширина колонки карусели
        @MainActor
        static var card: CGFloat { size.card }
        static let cardGap: CGFloat = 8
        /// Боковые поля выдачи — 16, а не общие 24 экрана: в макете `2118:17378`
        /// карусель и заголовки стоят на x = 16 (правка пользователя 2026-10-03).
        static let side: CGFloat = 16
        /// Обложка → подписи
        static let coverGap: CGFloat = 6
        /// Постер кино и книги — 2:3 (макеты: 109 × 163.5, у small 86 × 129)
        static let posterAspect: CGFloat = 109.0 / 163.5
        static let coverRadius = PlusRadius.movieChip
        /// Собственное поле секции — по размеру карточек (`CardMetrics`). Поля
        /// самого заголовка (16/12) макетные у обоих размеров.
        static var sectionVertical: CGFloat { size.sectionVertical }
        static let headerTop: CGFloat = 16
        /// Заголовки каруселей выдачи — на 8 плотнее макетных 16: и между каруселями,
        /// и над верхней (правки пользователя 2026-10-05). «Искали недавно» — с 16.
        static let resultsHeaderTop: CGFloat = 8
        static let headerBottom: CGFloat = 12
        /// Строка заголовка — 28, как в `header / static` обоих макетов (56 = 16 + 28
        /// + 12). Стиль UI kit — 24 при интерлиньяже 100 %, поэтому строку держит рамка
        /// с полями по 2, а текст стоит по её центру — на той же базовой линии, что в Фигме.
        /// Без рамки заголовок сидел на 2 выше, а карусель под ним — на 4.
        static var headerLine: CGFloat { EntitySectionLayout.headerLine }
        /// Зазор «заголовок ↔ шеврон» из макета
        static let headerGap: CGFloat = 2
        static let chevronBox: CGFloat = 20
        /// Зазор между низом выдачи и верхом поднятого бара
        static let barGap: CGFloat = 12
        static var skeletonCards: Int { size.skeletonCards }
        /// Правое поле подписи квадратной карточки: в макете текст уже колонки на 8
        static let labelTrailing: CGFloat = 8
        /// Подпись всегда высотой под максимум — две строки названия и строка
        /// подписи (Text S, 16): скелетон и загруженная карточка одного габарита,
        /// и пришедшая выдача не двигает карусели под собой (жалоба 2026-10-03).
        static let labelHeight: CGFloat = 3 * PlusTextSize.textS.lineHeight
        /// Полоски скелетона на месте строк: 12 из 16, по центру строки.
        static let skeletonBar: CGFloat = 12
        static let skeletonBarInset: CGFloat = (PlusTextSize.textS.lineHeight - skeletonBar) / 2
        /// Полосы подписи — доли ширины карточки: 88 и 60 у прежней колонки 109,
        /// у small 69 и 47 — иначе верхняя вылезала бы за карточку.
        @MainActor
        static var skeletonTitleBar: CGFloat { (card * 0.8).rounded() }
        @MainActor
        static var skeletonSubtitleBar: CGFloat { (card * 0.55).rounded() }
        /// Полоса на месте заголовка секции — 16 по высоте глифов кегля 24 (пропорция
        /// та же, что у полос подписи). Ширина — под название средней длины.
        static let skeletonHeaderBar: CGFloat = 16
        static let skeletonHeaderWidth: CGFloat = 96
        /// Обложка проявляется поверх бледной заливки скелетона, без второго,
        /// яркого серого (правка пользователя 2026-10-03) — общим `PlusSkeleton`.
        static let coverAppear: Animation = PlusSkeleton.appear

        // Карточка книги — `card / book` ДС (`8423:59895`): высота — как у постера
        // той же карусели, ширина — по пропорциям обложки.
        @MainActor
        static var bookCoverHeight: CGFloat { card / posterAspect }
        /// Сама книга — общий рисунок `BookFigure` (он же на экране книги и в «Книгах
        /// писателя»).
        @MainActor
        static var book: BookFigureGeometry { BookFigureGeometry(coverHeight: bookCoverHeight) }

        /// «Искали недавно» — лента вперемешку: обложки разной высоты стоят на одном
        /// низе, а подписи — на одной линии (`cover` макета: 129 и квадрат внизу).
        /// Бокс — по самой высокой обложке: постер и книга одной высоты.
        @MainActor
        static var recentsCoverBox: CGFloat { card / posterAspect }
    }

    private static let recentsTitle = "Искали недавно"

    var body: some View {
        // Признак общий с затемнением (`SearchOverlay`) — иначе слои разъезжались бы.
        ZStack {
            // Распорка под наблюдатели: им нужна живая вью и тогда, когда слоя нет.
            Color.clear
                .allowsHitTesting(false)
                .onChange(of: search.isActive, initial: true) { _, active in
                    // Пока слой гаснет, поддерево заморожено — менять можно смело.
                    if isSearchOpen || !isShown { showsResults = active }
                }
                .onChange(of: isShown) { _, shown in
                    // Погасший слой встретит следующее открытие уже нужной лентой.
                    if !shown { showsResults = search.isActive }
                }
                .onChange(of: search.hasHistory, initial: true) { _, hasHistory in
                    // Новой транзакцией: стирание истории приходит с выключенными
                    // анимациями, а переход списков должен сыграть.
                    withTransaction(Transaction()) { showsDiscovery = !hasHistory }
                }
                .onChange(of: showsResults) { _, results in
                    // Нулевое состояние уже снято и гаснет замороженным, со списком
                    // истории на месте, — флаг списка снимаем без анимации.
                    guard results, search.isHistoryShown else { return }
                    var instant = Transaction()
                    instant.disablesAnimations = true
                    withTransaction(instant) { search.dismissHistory() }
                }

            if isShown { layer }
        }
        // Слой проявляется и гаснет **той же кривой, что затемнение** под ним
        // (`SearchOverlayConfig.fade`), — одним движением с экраном поиска. Без
        // неё он вставал по транзакции, в которой сменился признак: фокус ставится
        // без анимации, и «Искали недавно» появлялась раньше затемнения, мгновенно
        // (жалоба пользователя 2026-10-03). Модификатором, а не анимацией на переходе:
        // его гасит `disablesAnimations` — тап по своему табу снимает поиск сразу.
        .animation(SearchOverlayConfig.fade, value: isShown)
    }

    /// Поиск открыт: поле в фокусе, просмотр без клавиатуры или уход в карточку.
    /// Не открыт, а слой ещё стоит — значит, закрывается: его держит уезжающая
    /// клавиатура.
    private var isSearchOpen: Bool {
        actionBar.isSearchFocused || search.isBrowsing || search.isSuspended
    }

    private var layer: some View {
        ZStack {
            if fieldMode.isAgent {
                // Агентский поиск: выдача на лету не показывается — запрос отправляют,
                // и ответ встаёт ходом в ленту. В слое всегда лента чата, и пустая тоже:
                // «Искали недавно» — только у обычного поиска (решение пользователя
                // 2026-12-25).
                SearchChatView(open: open, zoom: zoom)
                    .transition(RecentsMotion.swap)
            } else if showsResults {
                results
                    .transition(RecentsMotion.swap)
            } else {
                zeroState
                    .transition(RecentsMotion.swap)
            }
        }
        // Кривая — у родителя (`.animation(_, value: isShown)` в `body`). У сетки
        // появление своё (`LayerMotion`), уход — тот же, вместе с затемнением.
        .transition(resultsStyle == .masonry
            ? .asymmetric(insertion: .opacity.animation(LayerMotion.mosaicAppear), removal: .opacity)
            : .opacity)
            #if DEBUG
            // `-debugExpandSection music|movies|books` — раскрыть раздел, когда
            // выдача пришла: тапнуть по заголовку из шелла нечем. Один раз за запуск.
            .task(id: search.sections.first?.domain.hits.first?.id) {
                guard let raw = UserDefaults.standard.string(forKey: "debugExpandSection"),
                      !Self.didDebugExpand,
                      search.sections.contains(where: { !$0.domain.hits.isEmpty })
                else { return }
                let kind: SearchState.Section.Kind? = switch raw {
                case "music": .music
                case "movies": .movies
                case "books": .books
                default: nil
                }
                guard let kind else { return }
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, !Self.didDebugExpand else { return }
                Self.didDebugExpand = true
                search.expand(kind)
            }
            // `-debugTapSearchHit <n>` — открыть первую карточку n-й непустой
            // секции выдачи (1 — первая): тапнуть по симулятору из шелла нечем,
            // а возврат в поиск иначе не проверить. В паре с `-debugCloseEntity`
            // даёт полный круг «ушёл — вернулся». Один раз за запуск: на возврате
            // выдача появляется снова, и тап повторился бы по кругу.
            .task(id: search.sections.first?.domain.hits.first?.id) {
                let section = UserDefaults.standard.integer(forKey: "debugTapSearchHit")
                guard section > 0, !Self.didDebugTapHit else { return }
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled, !Self.didDebugTapHit else { return }
                let filled = search.sections.filter { !$0.domain.hits.isEmpty }
                // Первая нажимаемая: персона (первой в карусели) экрана не имеет.
                guard filled.indices.contains(section - 1),
                      let route = filled[section - 1].domain.hits.first(where: { $0.route != nil })?.route
                else { return }
                Self.didDebugTapHit = true
                open(route)
            }
            #endif
    }

    /// Выдача: обзор каруселями и раскрытый раздел над ним.
    private var results: some View {
        // Обзор остаётся в дереве под разделом — со своей позицией скролла: «Назад»
        // возвращает туда же, где пользователь был. Раздел вставляется поверх.
        ZStack {
            content
                .opacity(search.expanded == nil ? 1 : 0)
                .animation(SectionMotion.overviewFade, value: search.expanded)
                .offset(x: search.expanded == nil ? 0 : -SectionMotion.overviewShift)
                .allowsHitTesting(search.expanded == nil)
                .accessibilityHidden(search.expanded != nil)

            if let kind = search.expanded {
                SearchSectionView(kind: kind, open: open, zoom: zoom)
                    .transition(.move(edge: .trailing))
            }
        }
        .animation(SectionMotion.push, value: search.expanded)
    }

    private var content: some View {
        ZStack {
            // Ветвление статическое: вид меняют в дебаг-меню, вне поиска, — здесь
            // переключать и анимировать нечего.
            switch resultsStyle {
            case .carousels: overviewList
            case .masonry: SearchMosaicView(open: open, zoom: zoom)
            }
            SearchEmptyState(isShown: resultsStyle == .masonry ? search.isMosaicEmpty : search.isEmptyResult)
            // У сетки ошибка — своя, по табам (`SearchMosaicView`); у каруселей — на месте
            // обзора целиком.
            if resultsStyle == .carousels {
                SearchErrorState(failure: search.overviewFailure, isRetrying: search.isReloading, retry: search.retry)
            }
        }
    }

    // MARK: Искали недавно

    /// Нулевое состояние: «Искали недавно», а пока истории нет — пустое, три карусели
    /// рекомендаций. Смена — тем же последовательным переходом, что «Искали недавно» ↔
    /// выдача: видно её только после «Удалить историю», первый найденный айтем
    /// появляется, пока на экране выдача.
    private var zeroState: some View {
        ZStack {
            // Экспериментальная Таскалка — вместо истории и рекомендаций (флаг дебаг-меню,
            // задача пользователя 2026-10-31). Ветвление статическое: флаг меняют вне поиска.
            if isTaskalkaEnabled {
                TaskalkaView(open: open)
            } else if showsDiscovery {
                discoveryList
                    .transition(RecentsMotion.swap)
            } else {
                recentsZeroState
                    .transition(RecentsMotion.swap)
            }
        }
    }

    /// «Искали недавно» — в виде выдачи: у сетки и история сеткой (переключаются
    /// вместе, одним пунктом дебаг-меню). Ветвление статическое, как у выдачи.
    @ViewBuilder
    private var recentsZeroState: some View {
        switch resultsStyle {
        case .carousels: carouselZeroState
        case .masonry: SearchRecentsMosaicView(open: open, zoom: zoom)
        }
    }

    // MARK: Пустое нулевое состояние

    /// Три карусели рекомендаций — у обоих видов выдачи одни (задача пользователя
    /// 2026-10-30): у сетки нечего показывать сеткой, это не история. Карусели и карточки —
    /// витринные, крупнее выдачи (правка пользователя того же дня): постеры главной
    /// Кинопоиска, исполнители кругом `MusicCard` Medium, книги главной Книг. Без шеврона —
    /// полного списка у рекомендаций нет.
    private var discoveryList: some View {
        ScrollView {
            VStack(spacing: 0) {
                discoveryMovies
                discoveryArtists
                discoveryBooks
            }
            // Первый заголовок — там же под статус-баром, что «Искали недавно»: у витринной
            // карусели над ним ещё поле секции и поле шапки.
            .padding(.top, Layout.resultsHeaderTop - ServiceCarouselLayout.sectionPad - EntitySectionLayout.headerTop)
            // Как у обзора: лента уходит под поле и клавиатуру, низ выкручивается из-под них.
            .padding(.bottom, keyboard.overlap + PlusMetrics.actionBarHeight + Layout.barGap)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.never)
        .onScrollPhaseChange { _, phase in dismissKeyboardOnScroll(phase) }
    }

    @ViewBuilder
    private var discoveryMovies: some View {
        if !cinema.isLoaded {
            CinemaRowSkeleton(title: SearchDiscovery.moviesTitle)
        } else if let row = SearchDiscovery.movies(cinema) {
            CinemaPosterCarousel(title: row.title, titles: row.titles, showsChevron: false, onOpen: open)
                // Как у каруселей выдачи: скролл ленты уводит клавиатуру.
                .onScrollPhaseChange { _, phase in dismissKeyboardOnScroll(phase) }
        }
    }

    private var discoveryArtists: some View {
        let width = MusicCarouselFit.medium.cardWidth
        return ServiceCarousel(
            title: SearchDiscovery.artistsTitle,
            cardHeight: MusicCardLayout.height(.medium, width: width, shape: .circle),
            showsChevron: false
        ) {
            if music.isLoaded {
                ForEach(SearchDiscovery.artists(music)) { item in
                    Button {
                        if let route = item.route { open(route) }
                    } label: {
                        MusicCard(
                            size: .medium,
                            width: width,
                            shape: .circle,
                            cover: item.cover,
                            title: item.title,
                            zoomRoute: item.route
                        )
                    }
                    .buttonStyle(PressScaleButtonStyle(pressedScale: PressMotion.cardScale))
                }
            } else {
                ForEach(0..<MusicCarouselFit.medium.whole + 1, id: \.self) { _ in
                    MusicCardSkeleton(size: .medium, width: width, shape: .circle)
                }
            }
        }
        .onScrollPhaseChange { _, phase in dismissKeyboardOnScroll(phase) }
    }

    @ViewBuilder
    private var discoveryBooks: some View {
        if !books.isLoaded {
            BooksRowSkeleton(title: SearchDiscovery.booksTitle)
        } else if let row = SearchDiscovery.books(books) {
            BooksCarousel(title: row.title, books: row.books, showsChevron: false, onOpen: open)
                .onScrollPhaseChange { _, phase in dismissKeyboardOnScroll(phase) }
        }
    }

    /// Лента «Искали недавно» и полный список истории над ней — тем же переходом, что
    /// раскрытый раздел у выдачи: список въезжает справа, лента отъезжает влево
    /// и гаснет, оставаясь в дереве.
    private var carouselZeroState: some View {
        ZStack {
            recentsSection
                .opacity(recentsOpacity)
                // Историю удалили целиком — ленты нет вовсе, заголовок вёл бы в пустоту.
                .opacity(search.recents.isEmpty ? 0 : 1)
                .opacity(search.isHistoryShown ? 0 : 1)
                .animation(SectionMotion.overviewFade, value: search.isHistoryShown)
                .offset(x: search.isHistoryShown ? -SectionMotion.overviewShift : 0)
                .allowsHitTesting(!search.isHistoryShown && !search.recents.isEmpty)
                .accessibilityHidden(search.isHistoryShown || search.recents.isEmpty)

            if search.isHistoryShown {
                SearchHistoryView(open: open, zoom: zoom)
                    .transition(.move(edge: .trailing))
            }
        }
        .animation(SectionMotion.push, value: search.isHistoryShown)
    }

    /// Нулевое состояние поиска — одна карусель вперемешку, сразу под статус-баром,
    /// как первая секция выдачи. Только при непустой истории — иначе пустое состояние.
    /// Заголовок с шевроном — переход в полный список истории (правка пользователя
    /// 2026-10-03), лента — не больше 12 карточек.
    private var recentsSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                Button(action: openHistory) {
                    header(Self.recentsTitle)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Self.recentsTitle)
                .accessibilityHint("Вся история")

                Spacer(minLength: 0)

                // Крестик удаления истории — как у сетки (`SearchRecentsMosaicView`),
                // на строке заголовка.
                SearchHistoryClearButton {
                    clearSearchHistoryFading($recentsOpacity, search: search)
                }
                .frame(height: Layout.headerLine)
                .padding(.top, Layout.headerTop)
                .padding(.trailing, Layout.side)
            }

            let recents = search.recents
            // Под полным списком лента остаётся в дереве — источники зума у неё
            // гасим, иначе они спорили бы со строками списка за тот же id.
            let zoomSources = search.isHistoryShown ? [] : recents.firstPerRouteIDs
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: Layout.cardGap) {
                    ForEach(recents) { hit in
                        // Тап отсюда историю не переставляет: лента сдвинулась бы
                        // под зумом открытой карточки, и на возврате он сворачивался
                        // бы не в ту карточку.
                        card(
                            hit,
                            coverBox: Layout.recentsCoverBox,
                            remembers: false,
                            zooms: zoomSources.contains(hit.id)
                        )
                    }
                }
                .padding(.horizontal, Layout.side)
            }
            .scrollIndicators(.hidden)
            // Как у каруселей выдачи: скролл уводит клавиатуру, поиск остаётся
            // на экране без неё (`SearchState.isBrowsing`).
            .onScrollPhaseChange { _, phase in dismissKeyboardOnScroll(phase) }
        }
        .padding(.vertical, Layout.sectionVertical)
        // Пустое место вокруг ленты не ловит касаний: тап мимо неё — по затемнению,
        // он закрывает поиск.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        #if DEBUG
        // `-debugOpenHistory 1` — открыть полный список истории: тапнуть по заголовку
        // из шелла нечем. Один раз за запуск.
        .task {
            guard UserDefaults.standard.bool(forKey: "debugOpenHistory"), !Self.didDebugHistory else { return }
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled, !Self.didDebugHistory else { return }
            Self.didDebugHistory = true
            openHistory()
        }
        #endif
    }

    /// В полный список истории — без клавиатуры, как в полные списки выдачи. Общий
    /// путь у заголовка и у `-debugOpenHistory`: флаг обязан воспроизводить то же
    /// состояние, что тап (ревью 2026-10-03).
    private func openHistory() {
        search.showHistory()
        if actionBar.isSearchFocused { keyboard.dismissSmoothly() }
    }

    private var overviewList: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                // Порядок секций даёт состояние: выдача приходит целиком, когда
                // ответили все три домена, и уже отранжированной по релевантности
                // запросу (см. `SearchState.sections`) — блоки не переставляются.
                ForEach(search.sections) { section in
                    carousel(section)
                }

            }
            // Кадр списка — во весь экран, а отступ только у содержимого: выдача
            // **уходит под** поле и клавиатуру и просвечивает сквозь их стекло (правка
            // пользователя 2026-08-25; прежде кадр поджимался и список обрывался над
            // баром). Отступ всё равно нужен: без него последняя карточка не
            // выкручивается из-под клавиатуры.
            //
            // Именно отступ содержимого, а не `safeAreaPadding` кадра: тот входит
            // в минимальную высоту списка, а с клавиатурой он больше места над ней
            // (553 против 477). Экран-носитель переполнялся, SwiftUI ставил стопку
            // по центру, и выдача с клавиатурой стояла на 38pt выше, чем без неё
            // (замер 2026-10-03).
            .padding(.bottom, keyboard.overlap + PlusMetrics.actionBarHeight + Layout.barGap)
        }
        .scrollIndicators(.hidden)
        // Клавиатура уходит с первого движения скролла — и вертикального, и каруселей
        // (правка пользователя 2026-10-03; прежде — только протяжкой в саму клавиатуру).
        // Убираем её сами и мягко (`dismissKeyboardOnScroll`), системный уход выключен:
        // он рывком — почти весь путь за первые ~0.17s, а за клавиатурой и поле (жалоба
        // 2026-10-03).
        // Фокус снимается вместе с ней, и выдача остаётся на экране без клавиатуры
        // (`SearchState.isBrowsing`).
        .scrollDismissesKeyboard(.never)
        .onScrollPhaseChange { _, phase in dismissKeyboardOnScroll(phase) }
        // Сверху — ровно безопасная зона, без добавки: в макете `2118:17378` выдача
        // начинается сразу под статус-баром. Прежний `safeAreaPadding(.top)` клал
        // сверху ещё 16pt системного поля.
    }

    // MARK: Секция

    @ViewBuilder
    private func carousel(_ section: SearchState.Section) -> some View {
        let domain = section.domain
        if domain.isLoading || !domain.hits.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                if domain.isLoading {
                    skeletonHeader(top: Layout.resultsHeaderTop)
                } else {
                    // Заголовок с шевроном — переход в полную выдачу раздела (задача
                    // пользователя 2026-10-03).
                    Button {
                        search.expand(section.id)
                        // В полный список — без клавиатуры (правка пользователя
                        // 2026-10-03): тем же мягким уходом, выдача — в просмотр.
                        if actionBar.isSearchFocused { keyboard.dismissSmoothly() }
                    } label: {
                        header(section.title, top: Layout.resultsHeaderTop)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(section.title)
                    .accessibilityHint("Вся выдача раздела")
                }

                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: Layout.cardGap) {
                        if domain.hits.isEmpty {
                            // Скелетон повторяет форму карточек своей секции, иначе
                            // приход выдачи перекладывал бы ленту.
                            ForEach(0..<Layout.skeletonCards, id: \.self) { _ in
                                skeletonCard(section.id)
                            }
                        } else {
                            ForEach(domain.hits) { hit in card(hit) }
                        }
                    }
                    .padding(.horizontal, Layout.side)
                }
                .scrollIndicators(.hidden)
                .onScrollPhaseChange { _, phase in dismissKeyboardOnScroll(phase) }
            }
            .padding(.vertical, Layout.sectionVertical)
        }
    }

    /// Заголовок секции с шевроном — `header / static` из макета: 24/28 и глиф 20
    /// сразу за текстом, а не у правого края.
    private func header(_ title: String, top: CGFloat = Layout.headerTop) -> some View {
        HStack(spacing: Layout.headerGap) {
            Text(title)
                .plusHeadline(.s)
                .foregroundStyle(Color.fillOne)

            // Правый шеврон — отзеркаленный `icon / dropleft`: своего ассета нет,
            // а глиф тот же (приём «не плодить зеркальные ассеты»).
            Image("iconDropleft")
                .renderingMode(.template)
                .resizable()
                .frame(width: Layout.chevronBox, height: Layout.chevronBox)
                .scaleEffect(x: -1)
                .foregroundStyle(Color.fillSubtitle)
                .offset(y: PlusMetrics.headerChevronDrop)
        }
        .frame(height: Layout.headerLine)
        .padding(.top, top)
        .padding(.bottom, Layout.headerBottom)
        .padding(.horizontal, Layout.side)
    }

    /// Заголовок секции в скелетоне — полоса без шеврона. Название врало бы
    /// о порядке: он известен, только когда ответили все домены, и до этого
    /// секции стоят в порядке по умолчанию (правка пользователя 2026-10-03).
    /// Габарит — как у настоящего заголовка: строка той же высоты и те же поля.
    private func skeletonHeader(top: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: PlusSkeleton.textRadius, style: .continuous)
            .fill(PlusSkeleton.fill)
            .frame(width: Layout.skeletonHeaderWidth, height: Layout.skeletonHeaderBar)
            .frame(height: Layout.headerLine)
            .padding(.top, top)
            .padding(.bottom, Layout.headerBottom)
            .padding(.horizontal, Layout.side)
            .accessibilityHidden(true)
    }

    // MARK: Карточка

    /// Карточка карусели. `coverBox` — общая высота места под обложку (лента
    /// вперемешку, «Искали недавно»): обложка стоит на его низу. `remembers` —
    /// переход кладёт айтем в «Искали недавно» (из выдачи — да, из самой ленты — нет).
    /// `zooms` — карточка источник зума своего экрана (см. `firstPerRouteIDs`).
    @ViewBuilder
    private func card(
        _ hit: SearchHit,
        coverBox: CGFloat? = nil,
        remembers: Bool = true,
        zooms: Bool = true
    ) -> some View {
        if let route = hit.route {
            Button {
                if remembers { search.remember(hit) }
                open(route)
            } label: {
                if hit.kind == .book {
                    bookCardBody(hit, coverBox: coverBox)
                } else {
                    cardBody(hit, coverBox: coverBox)
                }
            }
            .buttonStyle(PressScaleButtonStyle(pressedScale: PressMotion.cardScale))
            // Источник зума экрана сущности — как миниатюра на витрине: экран
            // разворачивается из карточки и на возврате сворачивается обратно в неё.
            // Без источника зум шёл из центра экрана и сворачивался в никуда.
            .modifier(SearchZoomSource(route: route, zoom: zooms ? zoom : nil))
        } else if hit.kind == .book {
            bookCardBody(hit, coverBox: coverBox)
        } else {
            cardBody(hit, coverBox: coverBox)
        }
    }

    /// Уход в сущность из выдачи. Клавиатура опускается, но сам поиск не сбрасывается:
    /// запомнили точку, и на возврате та же выдача встанет на экран — без клавиатуры,
    /// с полем внизу (`SearchState.isBrowsing`).
    private func open(_ route: EntityRoute) {
        search.suspend(tab: navigation.activeTab, depth: navigation.depth)
        actionBar.isSearchFocused = false
        // Обычным способом: карточка фильма встаёт слоем поверх хрома, альбом
        // и книга пушатся в стек — и там, и там выдача остаётся под открытым
        // экраном, потому что живёт на том, с которого поиск открыли
        // (`SearchLayers`, глубина в `SearchState.hostDepth`).
        navigation.open(route)
    }

    private func cardBody(_ hit: SearchHit, coverBox: CGFloat? = nil) -> some View {
        // Исполнитель по макету центрирован — и обложка кругом, и подпись по центру.
        let isArtist = hit.kind.isRoundArtwork

        return VStack(alignment: isArtist ? .center : .leading, spacing: Layout.coverGap) {
            cover(hit)
                .frame(height: coverBox, alignment: .bottom)

            VStack(alignment: isArtist ? .center : .leading, spacing: 0) {
                Text(hit.title)
                    .plusText(.textS, .medium)
                    .foregroundStyle(Color.fillOne)
                    .lineLimit(2)
                    .multilineTextAlignment(isArtist ? .center : .leading)

                if !hit.subtitle.isEmpty {
                    Text(hit.subtitle)
                        .plusText(.textS, .medium)
                        .foregroundStyle(Color.fillSubtitle)
                        .lineLimit(1)
                }
            }
            // Подпись — своей высоты, а не той, что предлагает рамка 48: строки YS Text
            // после округления до пикселя чуть выше 16, две строки названия в 48
            // не влезали на доли пункта, и SwiftUI обрезал их до одной (замер
            // 2026-10-03, в макете — две). Габарит карточки держит рамка ниже.
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: isArtist ? .center : .leading)
            // В макете подпись уже колонки: длинное название обрывается раньше
            // правого края карточки (у квадратов; см. `labelTrailing`).
            .padding(.trailing, labelTrailing(hit.kind))
            .frame(height: Layout.labelHeight, alignment: .top)
        }
        .frame(width: Layout.card)
        .contentShape(.rect)
    }

    private func cover(_ hit: SearchHit) -> some View {
        let shape: AnyShape = hit.kind.isRoundArtwork
            ? AnyShape(Circle())
            : AnyShape(RoundedRectangle(cornerRadius: Layout.coverRadius, style: .continuous))

        // Заливка — ровно та же, что у скелетона: карточка встаёт на его место
        // без смены цвета. Плейсхолдер загрузчика прозрачный — у `ArtworkImage`
        // он свой, ярче, и ложился поверх заливки вторым серым.
        return PlusSkeleton.fill
            .frame(width: Layout.card)
            .frame(height: coverHeight(hit.kind))
            .overlay {
                if let source = hit.artwork {
                    ResolvedArtwork(source: source, appear: Layout.coverAppear) { image in
                        image.resizable().scaledToFill()
                    } placeholder: {
                        Color.clear
                    }
                }
            }
            .clipShape(shape)
            .coverArtworkMissing(hit.artwork == nil)
            .coverBorder(shape)
    }

    // MARK: Карточка книги

    /// Книга в небольшой проекции — макет `2311:25096`: обложка своих пропорций
    /// (ширина карточки по ней, обложка не режется), за ней выглядывает блок страниц,
    /// у корешка — притенённый сгиб.
    private func bookCardBody(_ hit: SearchHit, coverBox: CGFloat? = nil) -> some View {
        let coverWidth = Self.bookCoverWidth(hit.artworkAspect)
        return VStack(alignment: .leading, spacing: Layout.coverGap) {
            bookFigure(coverWidth: coverWidth) {
                if let source = hit.artwork {
                    ResolvedArtwork(source: source, appear: Layout.coverAppear) { image in
                        image.resizable().scaledToFill()
                    } placeholder: {
                        Color.clear
                    }
                }
            }
            .frame(height: coverBox, alignment: .bottom)

            VStack(alignment: .leading, spacing: 0) {
                Text(hit.title)
                    .plusText(.textS, .medium)
                    .foregroundStyle(Color.fillOne)
                    .lineLimit(2)
                if !hit.subtitle.isEmpty {
                    Text(hit.subtitle)
                        .plusText(.textS, .medium)
                        .foregroundStyle(Color.fillSubtitle)
                        .lineLimit(1)
                }
            }
            // Своей высоты — см. `cardBody`.
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.trailing, labelTrailing(.book))
            .frame(height: Layout.labelHeight, alignment: .top)
        }
        .frame(width: Layout.book.frameSize(coverWidth: coverWidth).width)
        .contentShape(.rect)
    }

    /// Ширина обложки книги — по её пропорциям в допустимых пределах.
    private static func bookCoverWidth(_ aspect: CGFloat?) -> CGFloat {
        Layout.book.coverWidth(aspect: aspect)
    }

    /// Книга целиком — общий рисунок (`BookFigure`). Обложку подставляет вызывающий —
    /// у скелетона на её месте только заливка.
    private func bookFigure(coverWidth: CGFloat, @ViewBuilder cover: () -> some View) -> some View {
        BookFigure(geometry: Layout.book, coverWidth: coverWidth) { cover() }
    }

    /// Скролл выдачи начался — клавиатура уходит мягко (`KeyboardDismissMotion`).
    /// Фаза `.interacting`, а не `.tracking`: касание без движения ещё не скролл.
    private func dismissKeyboardOnScroll(_ phase: ScrollPhase) {
        guard phase == .interacting, actionBar.isSearchFocused else { return }
        keyboard.dismissSmoothly()
    }

    /// Правое поле подписи: у квадратов — 8 (текст уже колонки), у исполнителя
    /// подпись по центру, у постеров и книг — по размеру карточек (в small его нет).
    private func labelTrailing(_ kind: SearchHit.Kind) -> CGFloat {
        switch kind {
        case .artist: 0
        case .track, .album, .playlist, .shelf, .station: Layout.labelTrailing
        case .movie, .book, .director, .writer, .actor, .series, .serial: Layout.size.posterLabelTrailing
        }
    }

    /// Квадрат у музыки, постер 2:3 у кино и книг. Режиссёр — постером, как соседи
    /// по карусели; писатель — во всю высоту книги, чтобы верх и низ фото стояли
    /// вровень с книгами (макет пользователя 2026-10-03).
    private func coverHeight(_ kind: SearchHit.Kind) -> CGFloat {
        switch kind {
        case .track, .album, .artist, .playlist, .shelf, .station: Layout.card
        case .movie, .book, .director, .actor, .series, .serial: Layout.card / Layout.posterAspect
        case .writer: Layout.bookCoverHeight
        }
    }

    /// Источник зума — только когда есть namespace (корень приложения). Общий
    /// с полной выдачей раздела (`SearchSectionView`).
    struct SearchZoomSource: ViewModifier {
        let route: EntityRoute
        let zoom: Namespace.ID?

        func body(content: Content) -> some View {
            if let zoom {
                content.matchedTransitionSource(id: route, in: zoom)
            } else {
                content
            }
        }
    }

    /// Скелетон — того же габарита, что карточка: обложка той же высоты, без кромки
    /// (у скелетонов её нет нигде), подпись той же фиксированной высоты. У книг —
    /// та же книга в проекции, только без обложки.
    @ViewBuilder
    private func skeletonCard(_ kind: SearchState.Section.Kind) -> some View {
        if kind == .books {
            let coverWidth = Self.bookCoverWidth(nil)
            VStack(alignment: .leading, spacing: Layout.coverGap) {
                bookFigure(coverWidth: coverWidth) { EmptyView() }
                skeletonLabel
            }
            .frame(width: Layout.book.frameSize(coverWidth: coverWidth).width)
            .accessibilityLabel("Загрузка")
        } else {
            let shape = RoundedRectangle(cornerRadius: Layout.coverRadius, style: .continuous)
            VStack(alignment: .leading, spacing: Layout.coverGap) {
                shape
                    .fill(PlusSkeleton.fill)
                    .frame(width: Layout.card)
                    .frame(height: kind == .movies ? Layout.card / Layout.posterAspect : Layout.card)
                skeletonLabel
            }
            .frame(width: Layout.card)
            .accessibilityLabel("Загрузка")
        }
    }

    /// Полоски на месте строк названия и подписи — по центру своих строк.
    private var skeletonLabel: some View {
        VStack(alignment: .leading, spacing: 2 * Layout.skeletonBarInset) {
            SkeletonBar(width: Layout.skeletonTitleBar, height: Layout.skeletonBar)
            SkeletonBar(width: Layout.skeletonSubtitleBar, height: Layout.skeletonBar)
        }
        .padding(.top, Layout.skeletonBarInset)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: Layout.labelHeight, alignment: .top)
    }
}

// MARK: - Пустая выдача

/// Пустая выдача — макет `19211:18594` (2026-10-31): «Ничего такого / не нашлось»,
/// Text L 18/24 Semibold, Fill/Seven, по центру. По вертикали — ровно посередине между
/// статус-баром и верхом клавиатуры (правка пользователя 2026-10-31; без клавиатуры —
/// до верха бара поиска внизу). Шапка выдачи (табы и чипсы) в расчёт не входит: текст
/// стоит в одной точке и в пустом табе, и в пустой выдаче целиком. Отступ считается
/// от состояния клавиатуры — текст едет вместе с ней, её кривой.
struct SearchEmptyState: View {
    /// Показан ли текст. Вью всегда в дереве: появляется и гаснет она сама — скейлом
    /// от центра текста вместе с прозрачностью (правка пользователя 2026-10-05: «через
    /// opacity + scale 0.6»). Вставкой с переходом скейл шёл бы от центра всего кадра,
    /// а текст стоит выше него на половину нижнего отступа — он съезжал бы к центру.
    let isShown: Bool

    @Environment(KeyboardObserver.self) private var keyboard
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // Место в раскладке — пустая рамка без минимального размера, текст — оверлеем.
        // Отступ снизу входил в минимальную высоту слоя выдачи: с поднятой клавиатурой
        // он не помещался, слой вырастал и уезжал вверх вместе с табами (жалоба
        // пользователя 2026-10-31; замер — кадр выдачи 778 → 794, верх 62 → 46).
        Color.clear
            .overlay { text }
            .allowsHitTesting(false)
    }

    private var text: some View {
        Text("Ничего такого\nне нашлось")
            .plusText(.textL, .semibold)
            .multilineTextAlignment(.center)
            .foregroundStyle(Color.fillSeven)
            // С «уменьшением движения» — одна прозрачность.
            .scaleEffect(isShown || reduceMotion ? 1 : SearchStateMotion.hiddenScale)
            .opacity(isShown ? 1 : 0)
            .animation(SearchStateMotion.change, value: isShown)
            .accessibilityHidden(!isShown)
            // Кадр слоя — безопасная зона: сверху статус-бар уже учтён, снизу
            // поджимаем до верха клавиатуры.
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.bottom, SearchStateMotion.bottomInset(keyboard))
    }
}

/// Появление и место текста на месте выдачи — общие у пустой выдачи и ошибки: они
/// встают в одной точке и одним движением.
@MainActor
enum SearchStateMotion {
    /// Из чего встаёт текст — по правке пользователя; не ноль, текст не «из ниоткуда».
    static let hiddenScale: CGFloat = 0.6
    /// Сильный ease-out: текст отвечает сразу и мягко встаёт.
    static let change: Animation = .timingCurve(0.23, 1, 0.32, 1, duration: 0.3)

    /// Сколько снизу над нижней безопасной зоной занято: клавиатурой, а без неё — баром
    /// поиска, опущенным на место таббара.
    static func bottomInset(_ keyboard: KeyboardObserver) -> CGFloat {
        let safeBottom = PlusChromeMetrics.bottomSafeArea
        let occupied = keyboard.isUp
            ? keyboard.overlap
            : PlusChromeMetrics.chromeBottom + PlusMetrics.actionBarHeight
        return max(0, occupied - safeBottom)
    }
}

// MARK: - Ошибка

/// Ошибка на месте выдачи — компонент `error` страницы «🚨 Ошибки» (`17064:124181`;
/// в поиске — `19298:102270` «Ошибка сетевая» и `19298:101768` «Ошибка ответа поиска»):
/// заголовок Text L Semibold Fill/One, подпись Text M Medium Fill/Subtitle, под ними accent L
/// «Обновить». Поля 32, текст — 20 сверху и снизу, строки через 8. Стоит там же, где
/// «Ничего такого не нашлось» (`SearchEmptyState`), — по центру между статус-баром и верхом
/// клавиатуры, без неё — до бара.
///
/// Появляется и гаснет тем же движением, что этот текст, — прозрачностью и скейлом от 0.6
/// (`SearchStateMotion`; правка пользователя 2026-11-02: «ошибку нужно показать плавно»).
/// Движение — своей транзакцией: ошибка встаёт на место скелетона в подмене без анимации
/// (`SearchMosaicView`), и та гасила её переход — блок выскакивал рывком. Вью всегда
/// в дереве: текст ушедшей ошибки держится, пока она гаснет.
struct SearchErrorState: View {
    /// `nil` — ошибки нет, блок погашен
    let failure: SearchFailure?
    /// Выдача собирается заново — на «Обновить» спиннер
    let isRetrying: Bool
    let retry: () -> Void

    @Environment(KeyboardObserver.self) private var keyboard
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shownFailure: SearchFailure = .failed
    /// Блок на виду — догоняет `failure` своим движением.
    @State private var isShown = false

    private enum Layout {
        static let side: CGFloat = 32
        static let textVertical: CGFloat = 20
        static let lineGap: CGFloat = 8
    }

    var body: some View {
        Color.clear
            .overlay { block }
            .onChange(of: failure, initial: true) { _, failure in
                if let failure { shownFailure = failure }
                let shows = failure != nil
                guard shows != isShown else { return }
                // Новой транзакцией: смена приходит и с выключенными анимациями.
                withTransaction(Transaction(animation: SearchStateMotion.change)) { isShown = shows }
            }
    }

    private var block: some View {
        VStack(spacing: 0) {
            VStack(spacing: Layout.lineGap) {
                Text(title)
                    .plusText(.textL, .semibold)
                    .foregroundStyle(Color.fillOne)
                Text(subtitle)
                    .plusText(.textM, .medium)
                    .foregroundStyle(Color.fillSubtitle)
            }
            .multilineTextAlignment(.center)
            .padding(.vertical, Layout.textVertical)

            PlusButton("Обновить", type: .accent, size: .l, state: isRetrying ? .loading : .normal, action: retry)
        }
        .padding(.horizontal, Layout.side)
        // С «уменьшением движения» — одна прозрачность.
        .scaleEffect(isShown || reduceMotion ? 1 : SearchStateMotion.hiddenScale)
        .opacity(isShown ? 1 : 0)
        .allowsHitTesting(isShown)
        .accessibilityHidden(!isShown)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.bottom, SearchStateMotion.bottomInset(keyboard))
    }

    /// Тексты — из макетов поиска; «соединиение» макета — опечатка, здесь «соединение».
    private var title: String {
        switch shownFailure {
        case .offline: "Что-то с интернетом"
        case .failed: "Что-то пошло не так"
        }
    }

    private var subtitle: String {
        switch shownFailure {
        case .offline: "Проверьте соединение\nи попробуйте обновить"
        case .failed: "Попробуйте обновить"
        }
    }
}

