import SwiftUI
import UIKit

// MARK: - Motion

/// Тайминги морфа action bar. Подбираются записью simctl + покадровый разбор.
enum ActionBarMotion {
    /// Морф ширин и opacity между четырьмя режимами.
    static let morph: Animation = .smooth(duration: 0.32)
    /// Интервал ротации плейсхолдера (открытый вопрос — стартовое значение 4s).
    static let placeholderInterval: Duration = .seconds(4)
    /// Установившаяся скорость вращения обложки, °/с.
    static let coverDegreesPerSecond: Double = 18
    /// Инерция диска: постоянная времени разгона и торможения (см. `CoverSpin`).
    /// Асимметрия намеренная — подхватывает быстро, докатывается долго, так читается
    /// маховик. Недобор угла на старте ω·τ = 6.3°, выбег после паузы ω·τ = 21.6°.
    static let coverSpinUp: Double = 0.35
    static let coverSpinDown: Double = 1.2
    /// Ниже этой остаточной скорости движение неразличимо — диск считается вставшим.
    static let coverSpinEpsilon: Double = 1.0

    /// Смена типа плеера (музыка ↔ книга ↔ кино) — кроссфейд с блюром.
    /// Числа взяты из нативного `BlurReplaceTransition(.downUp)`: opacity 0, blur 7,
    /// scale 0.9, anchor .center. Сам `.transition(.blurReplace)` здесь не годится —
    /// он удаляет вью из дерева, а уходящий плеер обязан продолжать сжиматься
    /// вместе с зоной, иначе замирает на своей ширине и наезжает на поле поиска.
    static let swapBlurRadius: CGFloat = 7
    static let swapScale: CGFloat = 0.9

    /// Появление и уход внутренностей мини-плеера на морфе круг ↔ пилюля: подписи,
    /// сердце с play и заливка прогресса. Только прозрачность и в обе стороны
    /// одинаково — двигаться им нечем, они разложены по раскрытой ширине
    /// (`ActionBarGeometry.miniPlayerExpandedWidth`).
    ///
    /// Своя кривая, а не общая морфа: 0.32 на прозрачность — это заметно дольше,
    /// чем нужно глазу, и элементы висят полупрозрачными почти весь переход.
    static let miniContentFade: Animation = .easeInOut(duration: 0.2)

    /// Кросс-поп смены play↔pause — идея `AnimatedIconButton` из MusicPlayer:
    /// обе иконки в дереве, уходящая утапливается, приходящая выныривает.
    static let iconSwap: Animation = .spring(response: 0.3, dampingFraction: 0.6)
    static let iconSwapScale: CGFloat = 0.4
    /// Хаптика транспорта — impact light, как на play/pause в MusicPlayer.
    static let transportHapticIntensity: CGFloat = 1.0
    /// Смена трека в подписях плееров — нативный `.blurReplace` (правка пользователя
    /// 2026-10-05): старое название уходит в блюр, новое из него проявляется. Смена
    /// текста на месте — ~300–400 мс, как у списков.
    static let trackSwap: Animation = .smooth(duration: 0.4)
}

extension View {
    /// Подписи трека меняются блюром при смене трека — в мини-плеере и в большом.
    /// Уходящая и приходящая копии лежат друг на друге (`ZStack`), а не стопкой.
    /// Reduce Motion — только прозрачность: в `.blurReplace` есть и масштаб.
    func trackSwap(id: String, alignment: Alignment = .leading) -> some View {
        modifier(TrackSwap(id: id, alignment: alignment))
    }
}

private struct TrackSwap: ViewModifier {
    let id: String
    let alignment: Alignment
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        ZStack(alignment: alignment) {
            content
                .id(id)
                .transition(reduceMotion ? .opacity : AnyTransition(.blurReplace))
        }
        .animation(ActionBarMotion.trackSwap, value: id)
    }
}

/// Состояние «бар поднят над клавиатурой». Обе величины считаются в BottomChrome
/// из ОДНОГО предиката и приезжают в бар одним значением — поэтому подъём и
/// раскладка зон физически не могут поменяться в разных апдейтах, а значит
/// и в разных транзакциях. Это и есть гарантия, что бар едет целиком.
struct ActionBarRaise: Equatable {
    /// Фокусная раскладка бара — и над клавиатурой, и в просмотре выдачи без неё
    /// (там бар опущен на место таббара, `lift` положительный).
    var isRaised = false
    var lift: CGFloat = 0
    /// Кривая текущего движения клавиатуры. `nil` — она стоит, и бар едет своим
    /// морфом режимов. Намеренно **не** попадает в `ActionBarLayout`: это не
    /// геометрия, а способ до неё доехать, и ключом анимации быть не должна —
    /// иначе смена самой кривой перезапускала бы переход.
    var motion: Animation?
    static let none = ActionBarRaise()
}

// MARK: - Geometry

/// Числа из figma-actionbar §4, которых нет в Tokens.swift.
/// Не `private`: ширину развёрнутой пилюли читает мини-плеер читалки —
/// он разворачивается в тот же размер, что и в баре.
enum ActionBarGeometry {
    static let searchPaddingH: CGFloat = 18
    static let searchIconBox: CGFloat = 24
    /// Насколько маска поля поиска выходит за его кадр, когда ничего не гасит (`SearchInputFade`).
    static let unmaskedInputBleed: CGFloat = 200
    /// Запас ширины поля поиска на каретку сверх текста.
    static let searchCaretAllowance: CGFloat = 4
    /// Кнопки без подложки (крест поля, play и лайк мини-плеера) — `PlusButton` plain L:
    /// круг 48 вокруг глифа 24 под отрицательным отступом, раскладка держит глиф.
    static var plainHitInset: CGFloat { (PlusButtonSize.l.height - PlusButtonSize.l.iconBox) / 2 }
    /// Зазор между полем ввода и крестом очистки.
    static let clearLeadingGap: CGFloat = 8
    /// Во что схлопывается крест, когда поле пустое. Не ноль: из нуля предмет появляется
    /// «из ниоткуда». Было 0.9 от правого края — на глифе 24 это 2 pt, скейла не видно,
    /// крест читался одной прозрачностью; затем 0.7 — и это мало (правки пользователя
    /// 2026-10-05). 0.4 от центра: крест раскрывается на месте вместе с прозрачностью.
    static let clearCollapsedScale: CGFloat = 0.4
    /// Обложка — на 4 от кромки, как у чипов книги и кино (`PlusMetrics.miniPlayerCover`).
    static let miniPlayerPaddingLeading: CGFloat = 4
    static let miniPlayerPaddingTrailing: CGFloat = 18
    /// Зазор тексты ↔ кнопки
    static let miniPlayerContentGap: CGFloat = 12
    /// Зазор обложка ↔ тексты. В макете он меньше, чем до кнопок.
    static let miniPlayerCoverGap: CGFloat = 8
    static let miniPlayerActionsGap: CGFloat = 18
    /// Кнопки пилюли — сердце и play, два глифа plain L через зазор.
    static var miniPlayerActionsWidth: CGFloat { PlusButtonSize.l.iconBox * 2 + miniPlayerActionsGap }
    /// Чип книги `2001:111014`: стекло со скруглением 8 и полями 4 вокруг обложки высотой 52;
    /// обложка — карточка книги (`BookFigure`, скругление 4 только справа). Ширина — от
    /// пропорций обложки, как у всех книг приложения (правка пользователя 2026-10-16):
    /// пока их нет — макетные 36.
    static let bookChipRadius: CGFloat = 8
    static let bookCoverRadius: CGFloat = 4
    static let bookChipPadding: CGFloat = 4
    static let bookCoverHeight: CGFloat = 52
    static let bookCoverDefaultWidth: CGFloat = 36

    static func bookCoverSize(aspect: CGFloat?) -> CGSize {
        guard let aspect else { return CGSize(width: bookCoverDefaultWidth, height: bookCoverHeight) }
        let range = BookFigureGeometry.aspectRange
        let clamped = min(max(aspect, range.lowerBound), range.upperBound)
        return CGSize(width: (bookCoverHeight * clamped).rounded(), height: bookCoverHeight)
    }

    static func bookChipSize(aspect: CGFloat?) -> CGSize {
        let cover = bookCoverSize(aspect: aspect)
        return CGSize(width: cover.width + 2 * bookChipPadding, height: cover.height + 2 * bookChipPadding)
    }

    /// AABB повёрнутого чипа книги — ширина для раскладки HStack.
    static func bookChipAABBWidth(aspect: CGFloat?) -> CGFloat {
        let chip = bookChipSize(aspect: aspect)
        let angle = CGFloat(chipRotation) * .pi / 180
        return chip.width * cos(angle) + chip.height * sin(angle)
    }
    static let movieChipSize = CGSize(width: 88, height: 54)
    static let movieChipPadding: CGFloat = 4
    static let movieFrameSize = CGSize(width: 80, height: 46)
    static let movieChipAABBWidth: CGFloat = 91.552
    static let chipRotation: Double = 4
    /// Поля бара в фокусе — поле поиска расширяется на 8pt с каждой стороны
    static let focusedScreenMargin: CGFloat = 16
    /// Кнопка «Назад» в поиске — круг 60 слева от поля, зазор 8 (`2385:34087`).
    static let backButtonSize: CGFloat = 60
    static let backButtonGap: CGFloat = 8
    /// Каретка поля 2 и строка за ней через 2 (`8414:4822`): «Поиск по всему» стоит
    /// на 4 правее начала поля — после каретки, а набранный текст — с начала, каретка за ним.
    static let caretWidth: CGFloat = 2
    static let caretGap: CGFloat = 2
    /// На сколько плеер уезжает вправо, скрываясь за кромкой экрана
    static let trailingEscape: CGFloat = 120

    /// Ширина пилюли в раскрытом виде: бар минус поля, круг поиска и зазор между зонами.
    ///
    /// Контент мини-плеера разложен по ней **всегда**, даже когда пилюля сжата в круг:
    /// иначе подписи и кнопки лежат по текущей ширине пилюли и на раскрытии приезжают
    /// слева направо вместе с её кромкой (жалоба пользователя 2026-08-29). С фиксированной
    /// шириной они стоят на своих местах, а морф остаётся чистым: растёт капсула,
    /// внутренности только проявляются.
    ///
    /// Считается от ширины экрана (`PlusMetrics.screenWidth`), а не замером вью — то же
    /// правило, что у сетки «Похожего»: мерить анимируемую ширину запрещено (CLAUDE.md).
    /// Круг поиска и поля постоянные, пилюля занимает весь остаток: на 402 — 286 (макет),
    /// на 390 — 274, на 440 — 324; левая зона остаётся кругом 60 на любой ширине.
    @MainActor
    static var miniPlayerExpandedWidth: CGFloat {
        PlusMetrics.screenWidth
            - PlusMetrics.screenMargin * 2
            - PlusMetrics.actionBarCompact
            - PlusMetrics.actionBarGap
    }
}

/// Резина свайпа по полю поиска. Формула из UIScrollView: f(x) = (x·d·c)/(d + c·x),
/// где d — асимптота отклика, c — начальная скорость. В нормированном виде это
/// p(x) = x/(x + d/c) ∈ [0,1): один прогресс на кадр, высота и ширина считаются от него,
/// поэтому синхронны по построению.
private enum SearchPullConfig {
    /// Слоп распознавания: до него живёт тап, резина ещё не тянется.
    static let activation: CGFloat = 8
    /// c из UIScrollView — доля хода пальца, которую капсула отдаёт на старте.
    static let rate: CGFloat = 0.55
    /// d по высоте: капсула 60 тянется максимум до 70.
    static let heightLimit: CGFloat = 10
    /// d по ширине: 16pt — около 4.5% ширины поля. Честное сохранение объёма дало бы
    /// 50pt сжатия при той же высоте, это карикатура.
    static let widthLimit: CGFloat = 16
    /// Путь пальца, на котором резина натянута наполовину.
    static let halfway: CGFloat = heightLimit / rate

    /// Порог фокуса по пути пальца вверх.
    static let triggerDistance: CGFloat = 44
    /// Порог снятия фокуса по пути пальца вниз. Меньше, чем на открытие: закрывать
    /// всегда должно быть легче, чем открывать, — то же правило, что у шторок.
    static let dismissDistance: CGFloat = 24
    /// Короткий резкий рывок открывает поиск, не дотягивая до порога.
    static let flickVelocity: CGFloat = 500
    static let flickMinDistance: CGFloat = 16
    /// Гистерезис, чтобы хаптика не дребезжала на границе порога.
    static let triggerHysteresis: CGFloat = 8
    static let tickHapticIntensity: CGFloat = 0.45

    /// Отпустили, не дотянув: возврат с едва заметной отдачей ~11%.
    static let release: Animation = .spring(duration: 0.32, bounce: 0.42)

    /// Нормированное натяжение 0…1.
    static func progress(travel: CGFloat) -> CGFloat {
        let x = max(0, travel - activation)
        return x / (x + halfway)
    }
}

/// Свайп по развёрнутой пилюле мини-плеера — смена трека (PRD общего поиска): обложка
/// с подписями идёт за пальцем и гаснет по мере сдвига, соседний трек въезжает вплотную
/// следом и проявляется (`trackOpacity`); кнопки и прогресс стоят и не гаснут.
private enum MiniPlayerSwipeConfig {
    /// Порог смены трека — доля шага между треками (на 402 — 61 из 202). На нём тик,
    /// как на пороге оттяга вверх: та же сила и тот же гистерезис (`SearchPullConfig`).
    static let commitFraction: CGFloat = 0.3
    /// Резкий рывок на отпускании меняет трек, не дотянув до порога, — числа рывка поля поиска.
    static let flickVelocity: CGFloat = SearchPullConfig.flickVelocity
    static let flickMinDistance: CGFloat = SearchPullConfig.flickMinDistance
    /// Листать некуда (трек без очереди): резина UIScrollView, как у оттяга вверх, —
    /// содержимое уходит за пальцем не дальше `rubberLimit` и возвращается.
    static let rubberLimit: CGFloat = 28
    static let rubberRate: CGFloat = SearchPullConfig.rate
    /// Доезд сменённого трека — пружина без отдачи со скоростью пальца на старте.
    static let landDuration: TimeInterval = 0.35
    /// Не дотянули — возврат пружиной с едва заметной отдачей. Не отдача оттяга вверх
    /// (0.42): там она на 10 pt растяжения, здесь на ходе до 60 pt подписи виляли бы.
    static let settleDuration: TimeInterval = 0.32
    static let settleBounce: Double = 0.15
    /// Потолок стартовой скорости пружин в долях пути за секунду: рывок с короткого
    /// хода не швыряет полосу.
    static let springVelocityLimit: Double = 12
    /// Сверху и снизу маска полосы шире её кадра: режет только по горизонтали.
    static let maskBleed: CGFloat = 16
    /// Reduce Motion: полоса не едет, а тускнеет за пальцем до `reducedDim` у порога;
    /// смена — старый трек гаснет, затем новый проявляется (по ~300 мс, правило «Движение»).
    static let reducedDim: Double = 0.5
    static let reducedFade: Animation = .easeInOut(duration: 0.3)

    static func rubber(_ x: CGFloat) -> CGFloat {
        let magnitude = abs(x)
        let pulled = magnitude * rubberLimit * rubberRate / (rubberLimit + rubberRate * magnitude)
        return x < 0 ? -pulled : pulled
    }

    /// На какой доле шага трек полосы гаснет целиком. Меньше шага — и уходящий исчезает
    /// раньше (пусто к ¾ хода), и приходящий проявляется позже (с ¼ хода): правка
    /// пользователя 2026-11-02, «немного быстрее / немного позже».
    static let fadeSpan: CGFloat = 0.75

    /// Прозрачность трека полосы от его сдвига (правка пользователя 2026-11-02): на месте 1,
    /// на `fadeSpan` шага в сторону 0, между — smoothstep, без излома. Функция одна на оба
    /// трека — каждый по своему расстоянию от места.
    static func trackOpacity(offset: CGFloat, page: CGFloat) -> Double {
        guard page > 0 else { return 1 }
        let t = min(abs(offset) / (page * fadeSpan), 1)
        return Double(1 - t * t * (3 - 2 * t))
    }
}

/// Сдвиг трека полосы мини-плеера и его прозрачность — одной функцией сдвига.
/// Анимируется только `slide` (доезд и возврат), прозрачность считается от него на
/// каждом кадре: на пружине она идёт ровно за сдвигом, а не своей интерполяцией.
/// `drag` — палец, не анимируется: его кадры не сбивают идущий доезд.
private struct LaneSlide: ViewModifier, Animatable {
    var slide: CGFloat
    let drag: CGFloat
    let page: CGFloat
    /// Reduce Motion: трек стоит и не гаснет — тусклость ведёт полоса целиком.
    let isStill: Bool

    var animatableData: CGFloat {
        get { slide }
        set { slide = newValue }
    }

    func body(content: Content) -> some View {
        let offset = slide + drag
        content
            .opacity(isStill ? 1 : MiniPlayerSwipeConfig.trackOpacity(offset: offset, page: page))
            .offset(x: isStill ? 0 : offset)
    }
}

// MARK: - Root

/// Action bar: высота 60, поля 24, две зоны с зазором 8 во всю ширину бара
/// (figma-actionbar §4). Один persistent HStack — ширины и opacity анимируются
/// на живых вью, скрытые слои остаются в дереве с opacity 0.
struct ActionBarView: View {
    /// Подъём над клавиатурой. Дефолт нужен для превью.
    var raise: ActionBarRaise = .none
    @Environment(ActionBarState.self) private var actionBar
    /// Текст запроса живёт в `SearchState`, а не в `@State` бара: по нему строится
    /// выдача, а её показывает отдельный слой (`SearchResultsView`).
    @Environment(SearchState.self) private var search
    #if DEBUG
    /// Лента агентского поиска — только для `-debugAgentSend`.
    @Environment(SearchChat.self) private var chat
    #endif
    @Environment(KeyboardObserver.self) private var keyboard
    @Environment(AppNavigationState.self) private var navigation
    /// Чей это бар: корня или экрана слоя фильма (см. `isLive`).
    @Environment(\.chromeLayer) private var chromeLayer
    @FocusState private var searchFocused: Bool

    /// Живой ли бар — его хром верхний на экране. У экранов, открытых из фильма
    /// дальше, свой хром в слое (2026-10-04), а корневой бар остаётся под слоем:
    /// фокус поиска берёт только верхний, иначе два поля тянули бы его друг у друга.
    private var isLive: Bool {
        navigation.isTop(layer: chromeLayer)
    }

    /// «Назад»: выйти из поиска совсем — стереть запрос, убрать клавиатуру, погасить
    /// просмотр выдачи. Клавиатура уходит тем же мягким уходом, что и на скролле выдачи.
    private func exitSearch() {
        // Из полной выдачи раздела «Назад» сперва возвращает к обзору каруселями —
        // как назад по стеку; из поиска выходит уже следующее нажатие.
        if search.isSubscreenShown {
            search.collapse()
            return
        }
        search.query = ""
        search.isBrowsing = false
        search.dropSuspension()
        let wasFocused = searchFocused
        // Фокус снимаем снаружи и **раньше поля**: снятый в самом поле фокус уводит
        // в просмотр без клавиатуры — и с пустым полем тоже, там «Искали недавно»
        // (см. onChange фокуса). А «Назад» из поиска выходит.
        // Режим на снятии фокуса не трогаем: пилюля музыки сворачивается в круг только
        // по активации поиска (правка пользователя 2026-10-10).
        actionBar.isSearchFocused = false
        if wasFocused {
            keyboard.dismissSmoothly()
            searchFocused = false
        }
    }

    var body: some View {
        @Bindable var search = search
        let layout = ActionBarLayout(
            mode: actionBar.mode,
            hasMusic: actionBar.music != nil,
            bookAspect: actionBar.bookCoverAspect,
            raise: raise
        )

        // Зазор переехал в padding правой зоны: `spacing` не интерполируется и прыгал
        // 8→0 в нулевом кадре фокуса, дёргая правую кромку поля.
        //
        // Поля экрана принадлежат зонам, а не бару: сам бар — во всю ширину экрана.
        // Общий `padding(.horizontal)` на баре загонял уезжающий плеер в чужую
        // систему координат, и он скрывался в чёрной полосе отступа вместо кромки
        // экрана. Значения полей не изменились: 24 в покое, 16 в фокусе (`2021:11283` —
        // search лежит на x=16 шириной 370 при ширине бара 402).
        //
        // Зона «Назад» — первой: вне поиска она нулевой ширины, и поле начинается
        // на тех же полях экрана, что и раньше; в поиске она выдвигается слева тем же
        // морфом, что и всё остальное (поле — с x = 84, как в `2385:34087`).
        HStack(spacing: 0) {
            SearchBackButton(layout: layout, action: exitSearch)
                .padding(.leading, layout.screenMargin)

            SearchPill(
                layout: layout,
                searchFocused: $searchFocused,
                // Ввод в поле — и только он — запоминает запрос на сессию (`SearchState.lastQuery`).
                // Только настоящая смена текста: поле на уходе фокуса пишет в привязку то же,
                // что в ней уже лежит, — и после «Назад» стирало бы запомненное пустотой.
                query: Binding(
                    get: { search.query },
                    set: { text in
                        guard text != search.query else { return }
                        search.query = text
                        search.rememberTyped(text)
                    }
                ),
                isBrowsing: $search.isBrowsing,
                // Стоит над клавиатурой, а не просто стоит: в просмотре раскладка
                // тоже фокусная, и крест (фокус полю) взводил волну ещё до подъёма.
                isBarSettled: keyboard.isUp && raise.motion == nil
            )
            .padding(.leading, layout.backGap)

            TrailingSlot(layout: layout)
        }
        .frame(height: PlusMetrics.actionBarHeight)
        .offset(y: layout.lift)
        // ЕДИНСТВЕННАЯ анимация бара. Порядок обязателен: она оборачивает и HStack,
        // и падинг, и offset — поэтому ширины зон, уезд плеера, поля 24→16 и подъём
        // меняются одним апдейтом, одной кривой, с одной точкой старта.
        // Ключ — сам `layout` (синтезированный ==), а не строка: нельзя «забыть поле»,
        // и на каждом проходе body больше не строится String.
        //
        // Кривая — клавиатурная, пока клавиатура едет, и морф режимов в остальное время.
        // Иначе бар шёл своей `.smooth(0.32)` против её ~0.25 с другой кривой, она
        // уходила вверх быстрее и на мгновение накрывала его собой.
        .animation(raise.motion ?? ActionBarMotion.morph, value: layout)
        #if DEBUG
        // `-debugKeyboardTrace 1` — каждая смена раскладки бара в лог (разбор дёрганья
        // при возврате из переключателя приложений, 2026-10-16).
        .onChange(of: layout) { old, new in
            guard UserDefaults.standard.bool(forKey: "debugKeyboardTrace") else { return }
            NSLog("[bar] trailing %.0f→%.0f raised %@→%@ lift %.0f→%.0f mode=%@ app=%d",
                  old.trailingWidth, new.trailingWidth, "\(old.isRaised)", "\(new.isRaised)",
                  old.lift, new.lift, "\(actionBar.mode)", UIApplication.shared.applicationState.rawValue)
        }
        #endif
        .onChange(of: searchFocused) { _, focused in
            // Бар под слоем решений не принимает: его поле теряет фокус само, уходя
            // с окна вместе с экраном, — это не выход из поиска на верхнем экране.
            guard isLive else { return }
            // Снятый фокус при непустой выдаче — в просмотр без клавиатуры (правка
            // пользователя 2026-10-03), и **в том же апдейте**, что и сам фокус.
            // Решение в корне приходило апдейтом позже: слой выдачи на кадр гас,
            // таббар проявлялся, и под выдачей мелькал экран (жалоба 2026-10-03).
            // Только если фокус сняли здесь, в поле (скролл выдачи, свайп по полю,
            // «Найти»): уход в карточку, тап по затемнению и «Назад» снимают его
            // снаружи, через `actionBar`, и решают за себя сами. С пустым полем —
            // тоже просмотр: на экране «Искали недавно» (нулевое состояние 2026-10-03).
            if !focused, actionBar.isSearchFocused, !search.isSuspended {
                search.isBrowsing = true
            }
            actionBar.isSearchFocused = focused
        }
        .onChange(of: actionBar.isSearchFocused) { _, focused in
            // Фокус берёт только живой бар, снимается — у всех.
            if focused, !isLive { return }
            if searchFocused != focused { searchFocused = focused }
        }
        #if DEBUG
        // Отладочные прогоны — только у корневого бара: у бара слоя они запускались бы
        // заново на каждом экране, открытом из фильма.
        .onAppear {
            if chromeLayer == nil, UserDefaults.standard.bool(forKey: "debugSearchFocus") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                    searchFocused = true
                }
            }
        }
        .task {
            // `-debugSearchQuery <текст>` — набрать запрос без клавиатуры: выдачу
            // из шелла иначе не увидеть, а печатать по одной букве симулятор не даёт.
            guard chromeLayer == nil,
                  let text = UserDefaults.standard.string(forKey: "debugSearchQuery"), !text.isEmpty else { return }
            // `-debugSearchDelay <сек>` отодвигает фокус: чтобы снять поиск, открытый
            // **с запушенного экрана**, он должен включиться уже после того, как пуш
            // доехал (отладочный тап витрины сам занимает 2.5с).
            let delay = UserDefaults.standard.object(forKey: "debugSearchDelay") as? Double ?? 1
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            searchFocused = true
            search.query = text
            search.rememberTyped(text)
        }
        .task {
            // `-debugAgentSend <текст>` — отправить запрос в ленту агентского поиска
            // (режим поля «Алиса»): тем же путём, что «Найти», — запрос в ленту, клавиатура
            // вниз. Напечатать и отправить из шелла нечем. Несколько запросов через `|`
            // идут подряд: следующий — через 2 с после конца прежнего ответа; так
            // проверяется продолжение разговора и смена ходов в ленте.
            guard chromeLayer == nil,
                  let text = UserDefaults.standard.string(forKey: "debugAgentSend"), !text.isEmpty else { return }
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            searchFocused = true
            try? await Task.sleep(for: .seconds(0.8))
            guard !Task.isCancelled else { return }
            for (index, query) in text.split(separator: "|").enumerated() {
                if index > 0 {
                    while chat.turns.last?.isFinished == false {
                        try? await Task.sleep(for: .milliseconds(200))
                        guard !Task.isCancelled else { return }
                    }
                    try? await Task.sleep(for: .seconds(2))
                    guard !Task.isCancelled else { return }
                }
                chat.send(String(query), search: search)
                if index == 0 { keyboard.dismissSmoothly() }
            }
        }
        .task {
            // `-debugSearchCycle` — фокус и расфокус поля по кругу. Нужен, чтобы снять
            // на видео **уход** затемнения: тапнуть по нему из шелла нечем, а именно
            // на обратном движении видно, отстаёт слой от клавиатуры или идёт с ней.
            guard chromeLayer == nil, UserDefaults.standard.bool(forKey: "debugSearchCycle") else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3))
                searchFocused = true
                try? await Task.sleep(for: .seconds(3))
                // Выход — как у «Назад»: тем же мягким уходом клавиатуры, что и скролл
                // выдачи. Голый уход клавиатуры теперь оставляет поиск открытым
                // в просмотре («Искали недавно», 2026-10-03), и затемнение не уходило бы.
                exitSearch()
            }
        }
        .task {
            // `-debugMorphCycle` — прогон всех четырёх режимов по кругу, чтобы снять
            // морф на видео: тапнуть по бару из шелла симулятора нельзя.
            guard chromeLayer == nil, UserDefaults.standard.bool(forKey: "debugMorphCycle") else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(1600))
                actionBar.cycleDebugMode()
            }
        }
        .task {
            // `-debugFullPlayer` — открыть и закрыть полноэкранный плеер музыки:
            // выезд и уход иначе не снять на видео, тапнуть по пилюле из шелла нечем.
            guard chromeLayer == nil, UserDefaults.standard.bool(forKey: "debugFullPlayer") else { return }
            try? await Task.sleep(for: .seconds(2))
            actionBar.openMusicPlayer()
            try? await Task.sleep(for: .seconds(6))
            actionBar.closeContentPlayer()
        }
        .task {
            // `-debugPlayCycle` — play/pause по кругу: инерцию вращения обложки
            // иначе не снять, кнопку из шелла не нажать.
            guard chromeLayer == nil, UserDefaults.standard.bool(forKey: "debugPlayCycle") else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(4))
                actionBar.toggleMusicPlayback()
            }
        }
        .task {
            // `-debugTrackEnd 1` — конец превью через 3 с после старта: следующий трек
            // очереди тем же путём, что от звука, — ждать 30 с иначе незачем.
            // Трек на паузе (холодный старт) — сперва play, как кнопка. В лог — что было
            // и что стало: `[queue] <трек> → <трек> (позиция/длина очереди)`.
            guard chromeLayer == nil, UserDefaults.standard.bool(forKey: "debugTrackEnd") else { return }
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            if !actionBar.isMusicPlaying, actionBar.music != nil {
                actionBar.toggleMusicPlayback()
                try? await Task.sleep(for: .seconds(1))
            }
            let before = actionBar.music?.title ?? "—"
            actionBar.musicTrackDidEnd()
            NSLog("[queue] %@ → %@ (%d/%d)", before, actionBar.music?.title ?? "—",
                  actionBar.queueIndex, actionBar.queue.count)
        }
        .task {
            // `-debugTapChip 1` — тап по чипу кино или книги: киноплеер и читалку
            // из бара иначе не открыть, тапнуть по симулятору из шелла нечем.
            // Пара к `-debugActionBar movie|book`. Задержка — с запасом на заставку.
            guard chromeLayer == nil, UserDefaults.standard.bool(forKey: "debugTapChip") else { return }
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            switch actionBar.mode {
            case .movie: if let movie = actionBar.movie { actionBar.watch(movie) }
            case .book: if let book = actionBar.book { actionBar.read(book) }
            case .search, .music: break
            }
        }
        #endif
    }
}

// MARK: - Layout

/// Раскладка бара. Ключевое правило: **ровно одна зона гибкая, вторая фиксированная**.
/// Ширины не вычисляются из измеренной ширины бара — измерение анимируемого размера
/// через GeometryReader замыкает цикл «измерил → пересчитал → анимировал → измерил»
/// и вешает рендер на 100% CPU (поймано в режиме music 2026-08-22).
///
/// Структура — ключ единственной анимации бара, поэтому в неё **не должно попадать
/// ни одной величины, меняющейся чаще, чем раз в переход** (`musicProgress`, `pull`,
/// угол обложки): иначе каждый тик получит пружину 0.32.
private struct ActionBarLayout: Equatable {
    /// Ширина правой зоны. **Всегда число**, и это главный инвариант раскладки:
    /// гибкой в баре может быть только левая зона, поэтому сумма зон по построению
    /// равна ширине бара, а «обе широкие» — состояние, которого не существует.
    ///
    /// Раньше роль гибкой зоны переключалась: в `.music` фиксировали поиск, в остальных
    /// режимах — плеер. Переключение `nil` ↔ число не интерполируется, и на кадре смены
    /// обе зоны оказывались гибкими и делили бар пополам: правую сжимало ниже круга,
    /// пилюля вылезала за неё, и клип срезал обложку слева (жалоба пользователя 2026-08-29).
    let trailingWidth: CGFloat
    let showMiniPlayer: Bool
    /// Плеер сейчас круг 60×60. Тап по нему разворачивает бар в музыку, а не открывает
    /// полноэкранный плеер (правило пользователя 2026-08-29).
    let isMiniPlayerCompact: Bool
    let showBookChip: Bool
    let showMovieChip: Bool
    let placeholderOpacity: Double
    let searchIconOnly: Bool
    let trackInfoOpacity: Double
    let progressOpacity: Double
    /// Фокусная раскладка: поле занимает бар целиком, плеер уезжает за кромку.
    /// Она же — у просмотра выдачи без клавиатуры (см. `BottomChrome.raise`).
    let isRaised: Bool
    /// Место под крест в поле — в фокусной раскладке, то есть и в просмотре выдачи.
    /// Виден крест только при непустом запросе (`SearchPill.clearButton`): это сброс
    /// текста, а выход из поиска — кнопка «Назад».
    let showsClear: Bool
    /// Кнопка «Назад» слева от поля — во всех состояниях поиска: пустой фокус, выдача
    /// в фокусе и без него (правка пользователя 2026-10-03, макет `2385:34087`).
    /// Выдача закрывает весь экран, до затемнения не дотянуться — это и есть выход.
    let showsBack: Bool
    /// Ширина зоны «Назад» и зазор от неё до поля: 0 вне поиска, 60 + 8 в поиске.
    let backWidth: CGFloat
    let backGap: CGFloat
    /// Подъём над клавиатурой — свойство ОБЩЕГО предка обеих зон, а не зоны.
    let lift: CGFloat
    let screenMargin: CGFloat
    /// Зазор между зонами (бывший HStack spacing).
    let gap: CGFloat

    @MainActor
    init(mode: ActionBarMode, hasMusic: Bool, bookAspect: CGFloat? = nil, raise: ActionBarRaise) {
        let compact = PlusMetrics.actionBarCompact
        isRaised = raise.isRaised
        showsClear = raise.isRaised
        showsBack = raise.isRaised
        backWidth = raise.isRaised ? ActionBarGeometry.backButtonSize : 0
        backGap = raise.isRaised ? ActionBarGeometry.backButtonGap : 0
        lift = raise.lift
        screenMargin = raise.isRaised ? ActionBarGeometry.focusedScreenMargin : PlusMetrics.screenMargin

        // Фокус поиска перекрывает режим: поле занимает бар целиком, плейсхолдер гаснет,
        // а плеер уезжает вправо за кромку экрана (`2021:11248` — в баре остаётся
        // только поле 370pt при полях 16).
        if raise.isRaised {
            trailingWidth = 0
            gap = 0
            // Слои остаются в дереве, чтобы уехать, а не мигнуть исчезновением.
            // Мини-плеер только в своих режимах: иначе в .book/.movie он оказывался
            // активным одновременно с чипом и проявлялся из блюра прямо во время уезда.
            showMiniPlayer = ActionBarState.showsMiniPlayer(mode: mode, hasMusic: hasMusic)
            // Уехавший за кромку плеер тапов не ловит — компактным его звать незачем.
            isMiniPlayerCompact = false
            showBookChip = mode == .book
            showMovieChip = mode == .movie
            placeholderOpacity = 0
            searchIconOnly = false
            trackInfoOpacity = 0
            progressOpacity = 0
            return
        }

        switch mode {
        case .search:
            showMiniPlayer = hasMusic
            isMiniPlayerCompact = hasMusic
            showBookChip = false
            showMovieChip = false
            placeholderOpacity = 1
            trackInfoOpacity = 0
            progressOpacity = 0
            searchIconOnly = false
            // Свёрнутый плеер — круг; без музыки правой зоны нет вовсе.
            trailingWidth = hasMusic ? compact : 0
            gap = hasMusic ? PlusMetrics.actionBarGap : 0

        case .music:
            showMiniPlayer = hasMusic
            isMiniPlayerCompact = false
            showBookChip = false
            showMovieChip = false
            // Фокус перехвачен ранним return выше — сюда попадаем только вне фокуса.
            trackInfoOpacity = 1
            progressOpacity = 1

            if !hasMusic {
                searchIconOnly = false
                placeholderOpacity = 1
                trailingWidth = 0
                gap = 0
            } else {
                // Поле сжимается в круг, плеер занимает раскрытую ширину. Она задана
                // числом, а не остатком: гибкой остаётся только левая зона (см. выше).
                searchIconOnly = true
                placeholderOpacity = 0
                trailingWidth = ActionBarGeometry.miniPlayerExpandedWidth
                gap = PlusMetrics.actionBarGap
            }

        case .book:
            showMiniPlayer = false
            isMiniPlayerCompact = false
            showBookChip = true
            showMovieChip = false
            placeholderOpacity = 1
            searchIconOnly = false
            trackInfoOpacity = 0
            progressOpacity = 0
            trailingWidth = ActionBarGeometry.bookChipAABBWidth(aspect: bookAspect)
            gap = PlusMetrics.actionBarGap

        case .movie:
            showMiniPlayer = false
            isMiniPlayerCompact = false
            showBookChip = false
            showMovieChip = true
            placeholderOpacity = 1
            searchIconOnly = false
            trackInfoOpacity = 0
            progressOpacity = 0
            trailingWidth = ActionBarGeometry.movieChipAABBWidth
            gap = PlusMetrics.actionBarGap
        }
    }
}

// MARK: - Search pill

private struct SearchPill: View {
    let layout: ActionBarLayout
    @FocusState.Binding var searchFocused: Bool
    @Binding var query: String
    /// Выдача открыта без фокуса — поле показывает запрос, а не плейсхолдер.
    /// Привязка, а не значение: крест закрывает и такой поиск.
    @Binding var isBrowsing: Bool
    /// Бар стоит: клавиатура не едет. По этому признаку взводится «Поиск по всему».
    let isBarSettled: Bool
    /// Ширина поля ввода — только для его маски (раскладку она не трогает).
    @State private var inputWidth: CGFloat = 0

    /// «Поиск по всему» взведён: в этом фокусе бар уже доехал до клавиатуры.
    /// Защёлка, а не прямое условие: клавиатура едет и без смены фокуса (переход
    /// на эмодзи, другая раскладка), и плейсхолдер мигал бы на каждом её сдвиге.
    @State private var isFocusedPlaceholderArmed = false
    /// Шкала волны «Поиск по всему»: 0 — не видно, 1 — вся строка на месте.
    @State private var focusedPlaceholderWave: Double = 0
    /// Волна в этом фокусе уже сыграна: второй показ (стёрли запрос) — без неё.
    @State private var didPlayFocusedPlaceholderWave = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Мягкий уход клавиатуры по «Найти» (`dismissSmoothly`).
    @Environment(KeyboardObserver.self) private var keyboard
    /// Агентский поиск: «Найти» отправляет запрос в ленту (`submit`).
    @Environment(SearchChat.self) private var chat
    @Environment(SearchState.self) private var search
    /// Режим поля (дебаг-меню «Поле поиска»): Люмен или Алиса вместо лупы, со своим
    /// свечением и своей серией фраз.
    @AppStorage(SearchFieldMode.storageKey) private var fieldMode = SearchFieldMode.defaultMode

    /// Натяжение резины 0…1. Живёт здесь, а не в `ActionBarState`: запись 120 раз
    /// в секунду в `@Observable` инвалидировала бы весь хром — плеер, таббар, подложку.
    @State private var pull: CGFloat = 0
    /// Хаптика порога уже отдана.
    @State private var tickArmed = false
    /// Текущий жест уже снял фокус. Открыть поиск обратно он больше не может:
    /// закрытие и открытие в одном протягивании — это всегда ошибка отсчёта,
    /// а не намерение пользователя.
    @State private var dismissedByPull = false

    private var stretch: CGFloat { pull * SearchPullConfig.heightLimit }

    /// Куда растёт капсула. Резина одна и та же, отличается только якорь:
    /// вне фокуса тянут вверх и на месте остаётся нижняя кромка (капсула идёт
    /// туда, куда сейчас уедет), в фокусе тянут вниз и на месте остаётся верхняя.
    /// Чистый transform поверх выросшего фрейма, раскладку не трогает.
    private var stretchOffset: CGFloat {
        searchFocused ? stretch / 2 : -stretch / 2
    }

    /// Сжимается только гибкая капсула: у круга 60pt те же 16pt — это 27% ширины,
    /// и HStack тащил бы за собой мини-плеер каждый кадр.
    private var squeeze: CGFloat {
        layout.searchIconOnly ? 0 : pull * SearchPullConfig.widthLimit
    }

    /// Поиск открыт в агентском режиме — поле в фокусе или просмотр ленты (фокусная
    /// раскладка бара): иконка Алисы в поле не показывается.
    private var hidesAgentIcon: Bool {
        fieldMode.isAgent && layout.isRaised
    }

    var body: some View {
        // Зазоры навешены на элементы, а не заданы общим `spacing`: в компактном круге
        // контент — это 60 − 18 − 18 = 24pt, ровно бокс иконки. Общий spacing 8 не
        // схлопывался вместе с полем, HStack переполнялся на 8 и центрировал содержимое —
        // лупа уезжала на 4pt влево (замер: 15.67 вместо 20.0).
        HStack(spacing: 0) {
            searchIcon
                // Агентский поиск открыт — иконки Алисы в поле нет, текст стоит от левого
                // поля (правка пользователя 2026-12-25); снаружи, в баре экранов, она на
                // месте. Иконка остаётся в дереве и схлопывается по ширине, как крест:
                // гаснет и уезжает в той же транзакции бара, что поднимает поле.
                .opacity(hidesAgentIcon ? 0 : 1)
                .frame(width: hidesAgentIcon ? 0 : ActionBarGeometry.searchIconBox)
                .padding(.trailing, layout.searchIconOnly || hidesAgentIcon ? 0 : iconTextGap)

            ZStack(alignment: .leading) {
                if !layout.searchIconOnly {
                    placeholderStack
                        .opacity(isBrowsing ? 0 : layout.placeholderOpacity)
                        // В просмотр бегущая фраза уходит сразу, без морфа бара:
                        // иначе 0.32 с она лежала бы на «Поиске по всему» (ревью
                        // 2026-10-03, возврат из карточки в «Искали недавно»). Только
                        // на входе: на выходе раскладка бара меняется тем же апдейтом,
                        // и без морфа фраза встала бы на финальный x поверх едущей
                        // лупы. Там её везёт морф, а «Поиск по всему» и так гаснет сразу.
                        .transaction(value: isBrowsing) { [isBrowsing] transaction in
                            if isBrowsing { transaction.animation = nil }
                        }
                    focusedPlaceholder
                }
                // Поле ввода живёт всегда, но до фокуса невидимо: пересоздавать его
                // по условию — значит терять фокус и каретку на первом же кадре.
                // Гейт по сырому фокусу, а не по раскладке: каретка и набранный текст
                // видны сразу, даже если клавиатура ещё не пришла. В просмотре выдачи
                // без фокуса поле тоже видно — внизу стоит тот запрос, чью выдачу видно.
                input
                    .opacity(searchFocused || isBrowsing ? 1 : 0)
            }

            // Крест живёт в дереве всегда и схлопывается в ноль по ширине.
            //
            // Раньше он вставлялся по `if` — то есть рождался уже на своём финальном
            // месте и просто проявлялся, читаясь как приклеенный к прилетевшему полю.
            // Теперь он с самого начала лежит в том же `HStack`, что и лупа с вводом,
            // поэтому едет вместе с правой кромкой поля: и когда та расширяется,
            // и когда поле поднимается над клавиатурой. Ширина и отступ интерполируются
            // в той же единственной транзакции бара, что и всё остальное.
            clearButton
                .scaleEffect(
                    isClearVisible ? 1 : ActionBarGeometry.clearCollapsedScale,
                    anchor: .center
                )
                .opacity(isClearVisible ? 1 : 0)
                // Появляется с первой буквой и уходит со стёртой — за 250 мс (правка
                // пользователя 2026-10-03). Своя анимация только на смену текста:
                // морф бара по-прежнему везёт единственная анимация бара.
                .animation(SearchClearMotion.fade, value: query.isEmpty)
                // Ширина анимируется, а это проход раскладки на кадр. Здесь он
                // несущий: без схлопывания ширины крест переполнит контент круга
                // 60pt и утащит лупу влево — та же ловушка, что описана выше про
                // общий `spacing`. Бар и так анимирует ширины зон, класс работы
                // не меняется.
                .frame(width: layout.showsClear ? ActionBarGeometry.searchIconBox : 0)
                .padding(.leading, layout.showsClear ? ActionBarGeometry.clearLeadingGap : 0)
                // Схлопнутый и погасший крест остаётся в дереве — гасим хит-тест
                // явно, иначе он ловил бы касания в свёрнутом поле.
                .allowsHitTesting(isClearVisible)
        }
        .padding(.horizontal, ActionBarGeometry.searchPaddingH)
        // Левая зона гибкая всегда: она забирает остаток бара после правой.
        // Ролями зоны больше не меняются — см. `ActionBarLayout.trailingWidth`.
        .frame(maxWidth: .infinity)
        .frame(height: PlusMetrics.actionBarHeight + stretch)
        // Свечение Люмена — между стеклом и содержимым, капсула его обрезает (как
        // в макете). У Алисы свечения нет: убрано правкой пользователя 2026-12-25.
        .background(alignment: .topLeading) {
            switch fieldMode {
            case .plain, .alisa: EmptyView()
            case .lumen: lumenGlow
            }
        }
        .glassPill()
        .clipShape(Capsule(style: .continuous))
        .contentShape(Capsule(style: .continuous))
        // Фрейм растёт вокруг центра — сдвиг на половину прижимает одну кромку
        // на месте, а уходит только противоположная (см. `stretchOffset`).
        .offset(y: stretchOffset)
        // simultaneousGesture, а не gesture: внутри капсулы живут TextField и крест,
        // у потомков приоритет выше, и обычный жест на родителе они бы перебили.
        .simultaneousGesture(pullGesture)
        .onTapGesture { searchFocused = true }
        // Сжатие ширины — внешним отступом, а не frame: HStack всё равно отдаёт
        // гибкому ребёнку весь остаток, поэтому правая зона не едет.
        .padding(.horizontal, squeeze / 2)
        .onChange(of: searchFocused) { _, focused in
            if focused, pull != 0 {
                withAnimation(ActionBarMotion.morph) { pull = 0 }
            }
            // Поиск открыли с запросом — открытие не пустое, и печати в этом фокусе
            // не будет: когда запрос сотрут, «Поиск по всему» встанет сразу (правка
            // пользователя 2026-10-05: печать — только на открытии пустого поиска).
            if focused, !query.isEmpty {
                didPlayFocusedPlaceholderWave = true
            }
            if !focused {
                isFocusedPlaceholderArmed = false
                didPlayFocusedPlaceholderWave = false
            }
        }
        .onChange(of: searchFocused && layout.isRaised && isBarSettled) { _, ready in
            guard ready else { return }
            // Строка уже «показана», но ждёт взвода (крест в просмотре: фокус есть,
            // бар только что доехал) — волну запускает взвод. Иначе её запустит
            // смена показа ниже, как только взвод её включит.
            let waiting = isFocusedPlaceholderShown && focusedPlaceholderWave == 0
            isFocusedPlaceholderArmed = true
            if waiting { playFocusedPlaceholderWave() }
        }
        // Из просмотра — в ввод, а строка уже стоит (пустое поле в просмотре): бар
        // поднимается вместе с ней. Взводим сразу, иначе между концом просмотра
        // и защёлкой строка гасла бы и проявлялась волной заново.
        .onChange(of: isBrowsing) { _, browsing in
            if !browsing, searchFocused, focusedPlaceholderWave == 1 {
                isFocusedPlaceholderArmed = true
                didPlayFocusedPlaceholderWave = true
            }
        }
        // Волна — один раз за фокус, когда бар доехал до клавиатуры. Вернулся
        // плейсхолдер потому, что стёрли запрос, — встаёт сразу, как системный:
        // стирают десятки раз за сессию, и полсекунды волны каждый раз — шум (ревью
        // анимации 2026-10-03). Гаснет всегда мгновенно — под первой буквой, на снятии
        // фокуса; без транзакции, иначе строка таяла бы обратной волной поверх текста.
        .onChange(of: isFocusedPlaceholderShown) { _, shown in
            var instant = Transaction()
            instant.disablesAnimations = true
            guard shown else {
                withTransaction(instant) { focusedPlaceholderWave = 0 }
                return
            }
            // В просмотре без фокуса (возврат из карточки в «Искали недавно») строка
            // просто стоит: поле никто не открывал.
            guard searchFocused else {
                withTransaction(instant) { focusedPlaceholderWave = 1 }
                return
            }
            // Фокус есть, а бар ещё едет к клавиатуре (крест в просмотре): проявление
            // на ходу читалось бы выездом снизу — ждём взвода (ревью 2026-10-03).
            guard isFocusedPlaceholderArmed else {
                withTransaction(instant) { focusedPlaceholderWave = 0 }
                return
            }
            playFocusedPlaceholderWave()
        }
    }

    /// «Поиск по всему» в фокусе: волной в первый раз за фокус, дальше — сразу.
    private func playFocusedPlaceholderWave() {
        var instant = Transaction()
        instant.disablesAnimations = true
        guard !didPlayFocusedPlaceholderWave else {
            withTransaction(instant) { focusedPlaceholderWave = 1 }
            return
        }
        didPlayFocusedPlaceholderWave = true
        withTransaction(instant) { focusedPlaceholderWave = 0 }
        withAnimation(.linear(duration: focusedPlaceholderWaveDuration)) {
            focusedPlaceholderWave = 1
        }
    }

    /// «Поиск по всему» на экране: поле пустое, и либо фокус и бар доехал
    /// до клавиатуры, либо просмотр «Искали недавно» без клавиатуры.
    private var isFocusedPlaceholderShown: Bool {
        query.isEmpty && (isBrowsing || (searchFocused && isFocusedPlaceholderArmed))
    }

    /// Вся волна — от первого глифа до последнего; с «уменьшением движения» —
    /// одна прозрачность строки.
    private var focusedPlaceholderWaveDuration: Double {
        reduceMotion
            ? SearchPlaceholderMotion.focusedReducedFade
            : focusedPlaceholderWaveStyle.total(glyphs: focusedPlaceholderText.count)
    }

    /// Свайп вверх по полю: капсула тянется как резина, на пороге открывается поиск.
    /// Фокус ставится только на отпускании — иначе бар прыгнет вверх из-под пальца.
    ///
    /// Обратное движение — свайп вниз по уже сфокусированному полю — снимает фокус:
    /// клавиатура уезжает, бар опускается. Здесь фокус снимается **сразу на пороге**,
    /// не дожидаясь отпускания: жест повторяет привычный сброс клавиатуры протягиванием,
    /// а он идёт за пальцем.
    private var pullGesture: some Gesture {
        // **Глобальное** пространство, не локальное. Снятие фокуса опускает бар из-под
        // пальца сразу на высоту клавиатуры, и в локальных координатах это читается как
        // рывок пальца вверх на те же ~300pt: жест, который только что закрыл поиск,
        // тут же видел «протяжку вверх за порог» и на отпускании открывал его обратно.
        // Ровно то, что ловится медленным свайпом вниз с задержкой перед отпусканием.
        // В глобальных координатах движение вью на замер не влияет.
        DragGesture(minimumDistance: SearchPullConfig.activation, coordinateSpace: .global)
            .onChanged { value in
                guard !searchFocused else {
                    // Та же резина, что на подъёме, только вниз: капсула тянется
                    // за пальцем, а на пороге отпускает клавиатуру.
                    pull = SearchPullConfig.progress(travel: value.translation.height)
                    if value.translation.height >= SearchPullConfig.dismissDistance {
                        searchFocused = false
                        dismissedByPull = true
                        // Резина расходится вместе со снятием фокуса — иначе капсула
                        // поехала бы вниз растянутой и «схлопнулась» уже на месте.
                        withAnimation(ActionBarMotion.morph) { pull = 0 }
                    }
                    return
                }
                // Один жест либо закрывает, либо открывает. Защёлка на случай, если
                // до отпускания придёт ещё что-нибудь, что сдвинет отсчёт.
                guard !dismissedByPull else { return }
                let travel = -value.translation.height
                // Без withAnimation: резина идёт за пальцем один в один.
                pull = SearchPullConfig.progress(travel: travel)
                updateTick(travel: travel)
            }
            .onEnded { value in
                tickArmed = false
                guard !dismissedByPull else {
                    dismissedByPull = false
                    pull = 0
                    return
                }
                guard !searchFocused else {
                    // Короткий рывок вниз закрывает, не дотягивая до порога, — зеркально
                    // тому, как рывок вверх открывает.
                    let down = value.translation.height
                    let flickDown = value.velocity.height >= SearchPullConfig.flickVelocity
                        && down >= SearchPullConfig.flickMinDistance
                        && down > abs(value.translation.width)
                    if down >= SearchPullConfig.dismissDistance || flickDown {
                        searchFocused = false
                        // Уходит вместе с баром — тем же морфом, что и подъём.
                        withAnimation(ActionBarMotion.morph) { pull = 0 }
                    } else {
                        // Не дотянули: резина возвращается сама, своей кривой.
                        withAnimation(SearchPullConfig.release) { pull = 0 }
                    }
                    return
                }
                let travel = -value.translation.height
                let flick = -value.velocity.height >= SearchPullConfig.flickVelocity
                    && travel >= SearchPullConfig.flickMinDistance
                    && travel > abs(value.translation.width)

                if travel >= SearchPullConfig.triggerDistance || flick {
                    searchFocused = true
                    // Резина расходится тем же морфом, каким бар переезжает в фокус.
                    withAnimation(ActionBarMotion.morph) { pull = 0 }
                } else {
                    withAnimation(SearchPullConfig.release) { pull = 0 }
                }
            }
    }

    /// Тик на пересечении порога: палец ещё внизу, но уже «взведено».
    private func updateTick(travel: CGFloat) {
        if travel >= SearchPullConfig.triggerDistance, !tickArmed {
            tickArmed = true
            UIImpactFeedbackGenerator(style: .medium)
                .impactOccurred(intensity: SearchPullConfig.tickHapticIntensity)
        } else if travel < SearchPullConfig.triggerDistance - SearchPullConfig.triggerHysteresis {
            tickArmed = false
        }
    }

    /// Настоящее поле ввода: даёт системную каретку, которой в макете отмечено
    /// место сразу за лупой (`2021:11248`, каретка на x=50).
    private var input: some View {
        TextField("", text: $query)
            .focused($searchFocused)
            // Видимую подсказку рисует `focusedPlaceholder`, а VoiceOver читает её здесь.
            .accessibilityLabel(focusedPlaceholderText)
            .textFieldStyle(.plain)
            // Каретка — Plus/Solid One, как в макете поля (`8414:4822`; правкой
            // пользователя 2026-10-05 была фиолетовой, до того — белой).
            .tint(Color.plusSolidOne)
            .foregroundStyle(Color.fillOne)
            // Text L・18/Semibold, как в макете (`8454:85`; до 2026-10-30 — Headline S).
            .plusTextField(.textL, .semibold)
            .submitLabel(.search)
            // «Найти» — тем же мягким уходом клавиатуры, что скролл выдачи: системный
            // уход перегружен в начало, и бар, едущий своей кривой, за ним отставал
            // (правка пользователя 2026-10-05). Дальше — как при любом снятом фокусе:
            // выдача в просмотре без клавиатуры.
            .onSubmit { submit() }
            // Без автокоррекции — и, как следствие, без строки автоподсказок
            // (QuickType): она стояла плашкой прямо под полем и отбирала у выдачи
            // полсотни пунктов (правка пользователя 2026-08-25).
            .autocorrectionDisabled(true)
            // Первая буква — заглавная: клавиатура открывается с включённым шифтом
            // (правка пользователя 2026-10-03; прежде заглавные были выключены
            // вовсе). Строку подсказок это не возвращает — её держит автокоррекция.
            .textInputAutocapitalization(.sentences)
            // opacity 0 в SwiftUI не выключает хит-тест: без этого невидимое поле
            // перехватывало бы касания мимо жеста резины. Гейт тот же, что и у opacity.
            .allowsHitTesting(searchFocused)
            .frame(maxWidth: .infinity, alignment: .leading)
            // Длинный запрос UIKit прокручивает влево и режет по левому краю поля — там его
            // гасит маска (правки пользователя 2026-10-31). Поле не двигается и не растёт:
            // любые перемены его кадра при наборе дёргали текст, а обрезка по кадру лишала
            // фокуса поле в круге поиска.
            .mask { SearchInputFade(overflow: inputOverflow) }
            // Ширина — только для маски, раскладку она не трогает.
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { inputWidth = $0 }
    }

    /// «Найти». В агентском поиске (режим поля «Алиса») — отправка: запрос уходит ходом
    /// в ленту, поле очищается (решения пользователя 2026-12-25). В остальных режимах —
    /// как было: поиск уже идёт на лету, «Найти» только убирает клавиатуру. Клавиатура
    /// в обоих случаях уходит одним и тем же мягким уходом — ответ читают без неё.
    private func submit() {
        if fieldMode.isAgent, !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            chat.send(query, search: search)
            query = ""
        }
        keyboard.dismissSmoothly()
    }

    /// На сколько запрос не влез в поле — только при вводе: без фокуса поле показывает
    /// начало строки, и гасить там нечего. Ширина текста — замером стилем поля, с запасом
    /// на каретку.
    private var inputOverflow: CGFloat {
        guard searchFocused, inputWidth > 0, !query.isEmpty else { return 0 }
        let font = PlusTextSize.textL.uiFont(.semibold)
        let text = (query as NSString).size(withAttributes: [.font: font]).width
            + ActionBarGeometry.searchCaretAllowance
        return max(text - inputWidth, 0)
    }

    /// Крест виден в поиске, когда в поле есть хоть один символ.
    private var isClearVisible: Bool {
        layout.showsClear && !query.isEmpty
    }

    /// Крест справа — **сброс текста** (правка пользователя 2026-10-03; выход из поиска
    /// теперь у кнопки «Назад»). Фокус остаётся: стёрли — набирают новое. В просмотре
    /// выдачи без клавиатуры поле получает фокус: иначе пустой запрос без клавиатуры
    /// оставил бы поиск ни в выдаче, ни во вводе. В макете 24×24 с полем 18 от правого
    /// края поля — на месте общего внутреннего отступа пилюли.
    private var clearButton: some View {
        // `PlusButton` plain L: белый 100 %, как «Назад» (правка пользователя 2026-10-05) —
        // приглушена только лупа, она знак поля, а не действие. Круг 48 — под
        // отрицательным отступом: раскладка поля держит глиф 24.
        PlusButton(icon: "iconCross", type: .plain, size: .l, accessibilityTitle: "Стереть запрос") {
            // Стёрли заполненное поле — «Поиск по всему» встаёт сразу, без печати:
            // печатается он только на открытии пустого поиска (правка пользователя
            // 2026-10-05).
            didPlayFocusedPlaceholderWave = true
            query = ""
            if !searchFocused { searchFocused = true }
        }
        .padding(-ActionBarGeometry.plainHitInset)
    }

    @ViewBuilder
    private var searchIcon: some View {
        switch fieldMode {
        case .lumen:
            // Голова Люмена 60×60 вместо лупы (макет `2777:32103`): кадр ролика — во всю
            // высоту поля от его левой кромки, центр там же, где у лупы (18 + 12 = 30).
            // Место в раскладке — бокс лупы, кадр выходит за него оверлеем: в круге 60
            // голова встаёт ровно в круг, а лишняя ширина не уводит её влево.
            Color.clear
                .frame(width: ActionBarGeometry.searchIconBox, height: ActionBarGeometry.searchIconBox)
                .overlay {
                    LumenHeadVideo()
                        .frame(width: LumenSearchLayout.head, height: LumenSearchLayout.head)
                }
        case .alisa:
            // Иконка Алисы вместо лупы (`AlisaIcon`, макет `3411:36989`). Место в раскладке —
            // бокс лупы, холст иконки выходит за него оверлеем, как голова Люмена: в круге 60
            // иконка стоит там же, где в поле.
            Color.clear
                .frame(width: ActionBarGeometry.searchIconBox, height: ActionBarGeometry.searchIconBox)
                .overlay {
                    AlisaIcon(canvas: AlisaSearchLayout.iconCanvas)
                        .offset(y: AlisaSearchLayout.iconDrop)
                }
        case .plain:
            Image("iconSearch")
                .renderingMode(.template)
                .resizable()
                .frame(width: ActionBarGeometry.searchIconBox, height: ActionBarGeometry.searchIconBox)
                .foregroundStyle(Color.fillSubtitle)
        }
    }

    /// Зазор иконка → текст: у лупы 8, у Люмена и Алисы текст стоит на 54 от кромки (макеты).
    private var iconTextGap: CGFloat {
        switch fieldMode {
        case .plain: 8
        case .lumen: LumenSearchLayout.textGap
        case .alisa: AlisaSearchLayout.textGap
        }
    }

    /// Свечение под головой — растр размытого эллипса из макета (`lumenSearchGlow`,
    /// с полями под блюр), повёрнутый вокруг своего центра.
    private var lumenGlow: some View {
        Image("lumenSearchGlow")
            .resizable()
            .frame(width: LumenSearchLayout.glowCanvas.width, height: LumenSearchLayout.glowCanvas.height)
            .rotationEffect(.degrees(LumenSearchLayout.glowRotation))
            .offset(
                x: LumenSearchLayout.glowCenter.x - LumenSearchLayout.glowCanvas.width / 2,
                y: LumenSearchLayout.glowCenter.y - LumenSearchLayout.glowCanvas.height / 2
            )
            .allowsHitTesting(false)
    }

    /// «Поиск по всему» — в фокусе, пока поле пустое (правка пользователя 2026-10-03).
    /// Бегущие фразы предлагают сервисы, а в фокусе поле уже ждёт ввода, и подсказка
    /// одна: искать можно по всему сразу.
    ///
    /// Проявляется волной, глиф за глифом (правка пользователя 2026-10-03), — на месте,
    /// когда бар уже доехал до клавиатуры (`isFocusedPlaceholderArmed`): проявление
    /// посреди подъёма читалось как выезд снизу. Гаснет мгновенно — под первой буквой,
    /// как системный плейсхолдер, и на снятии фокуса, ещё до того, как бар тронулся.
    /// Шкала волны меняется только вместе с видимостью, а та — никогда в одном апдейте
    /// с раскладкой бара, поэтому геометрию её анимация не перехватывает.
    private var focusedPlaceholder: some View {
        Text(focusedPlaceholderText)
            .plusText(
                .textL,
                .semibold,
                wave: focusedPlaceholderWaveStyle,
                progress: focusedPlaceholderWave,
                reduceMotion: reduceMotion
            )
            // Fill/Seven, как бегущие фразы, — макет поля `8414:4822` (цвета поправлены
            // пользователем 2026-10-31; прежде Fill/Eight).
            .foregroundStyle(Color.fillSeven)
            .frame(height: SearchPlaceholderMotion.lineHeight, alignment: .leading)
            // Строка стоит за кареткой, а не под ней.
            .padding(.leading, ActionBarGeometry.caretWidth + ActionBarGeometry.caretGap)
            .frame(maxWidth: .infinity, alignment: .leading)
            .allowsHitTesting(false)
            // Для VoiceOver подсказка — у самого поля, вторая копия была бы шумом.
            .accessibilityHidden(true)
    }

    fileprivate static let focusedPlaceholderText = "Поиск по всему"
    /// В агентском поиске поле ждёт вопроса, а не названия (текст выбран пользователем
    /// 2026-12-25).
    fileprivate static let agentPlaceholderText = "Спросите что угодно"

    private var focusedPlaceholderText: String {
        fieldMode.isAgent ? Self.agentPlaceholderText : Self.focusedPlaceholderText
    }

    private var focusedPlaceholderWaveStyle: HeadlineWave {
        fieldMode.isAgent ? SearchPlaceholderMotion.agentFocusedWave : SearchPlaceholderMotion.focusedWave
    }

    private var placeholderStack: some View {
        ZStack(alignment: .leading) {
            // Пауза совпадает с гашением плейсхолдера — значит по раскладке.
            SearchPlaceholderTicker(
                isPaused: layout.isRaised || isBrowsing,
                phrases: placeholderPhrases,
                color: placeholderColor
            )
            // Другая серия — цикл и номер фразы с начала.
            .id(fieldMode)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // Без `clipped()`: он срезал бы 4pt хода подмены. Границу и так держит
        // капсула поля, а фразы заведомо уже доступной ширины.
        .allowsHitTesting(false)
    }

    /// Цвет бегущих фраз: Fill/Seven макета поля, у Алисы — ступенью ярче, Fill/Six
    /// (правка пользователя 2026-12-25: на фиолетовом свечении фразы читались слабо).
    private var placeholderColor: Color {
        fieldMode == .alisa ? .fillSix : .fillSeven
    }

    /// Серия бегущих фраз — своя у каждого режима поля.
    private var placeholderPhrases: [String] {
        switch fieldMode {
        case .plain: SearchPlaceholderTicker.phrases
        case .lumen: SearchPlaceholderTicker.lumenPhrases
        case .alisa: SearchPlaceholderTicker.alisaPhrases
        }
    }
}

/// Поле поиска с Люменом — макет `2777:32103` (пилюля 60 в высоту, координаты от её
/// левой верхней кромки).
private enum LumenSearchLayout {
    /// Голова — кадр 60×60 в левом верхнем углу поля.
    static let head: CGFloat = 60
    /// Текст — с x 54: 18 поля + 24 бокса лупы + 12.
    static let textGap: CGFloat = 12
    /// Растр свечения — холст SVG макета с полями под блюр (эллипс 204.69×48.93
    /// в линейном градиенте `#187DF5` → 0, блюр 80 панели Figma).
    static let glowCanvas = CGSize(width: 364.687, height: 208.933)
    /// Центр эллипса и поворот — из макета.
    static let glowCenter = CGPoint(x: 64.2, y: 26.4)
    static let glowRotation: Double = -9.69
}

/// Поле поиска с Алисой — макет `3411:36977` (та же пилюля, координаты от её левой
/// верхней кромки). Свечения из макета в поле нет — убрано правкой пользователя
/// 2026-12-25.
private enum AlisaSearchLayout {
    /// Холст иконки: в макете 45.43, округлён до целого вправо и вниз — контур на месте.
    static let iconCanvas: CGFloat = 46
    /// Холст стоит на (7, 8), его центр — (30, 31): на 1 ниже центра бокса лупы (30, 30).
    static let iconDrop: CGFloat = 1
    /// Текст — с x 54, как у Люмена: 18 поля + 24 бокса лупы + 12.
    static let textGap: CGFloat = 12
}

/// Подмена плейсхолдера поиска.
private enum SearchPlaceholderMotion {
    /// Ход по вертикали: уходящий вниз, приходящий сверху.
    static let travel: CGFloat = 4
    /// Уход: обычный ease-in-out — фраза спокойно убирается с дороги.
    /// Длительность парная с `swapOutDuration`, их правят вместе: по одной анимируется
    /// движение, по второй ждёт цикл подмены.
    static let swapOut: Animation = .timingCurve(0.4, 0, 0.6, 1, duration: 0.26)
    static let swapOutDuration: Duration = .milliseconds(260)
    /// Приход: сильный ease-out, движение видно с первого кадра, торможение длинное.
    static let swapIn: Animation = .timingCurve(0.23, 1, 0.32, 1, duration: 0.36)
    /// Пауза между уходом и приходом. Глаз должен увидеть пустое поле — тогда смена
    /// читается как «одна фраза сменила другую», а не как проявление сквозь неё.
    static let swapGap: Duration = .milliseconds(100)
    /// Высота строки плейсхолдера — тот же стиль, что у фраз (Text L・18/Semibold).
    static var lineHeight: CGFloat { PlusTextSize.textL.lineHeight }
    /// Волна «Поиск по всему» — на месте, когда бар уже стоит: к этому времени бегущая
    /// фраза погасла вместе с подъёмом, и нахлёста нет. Символы встают резко, без
    /// проявления прозрачностью и без сдвига — как печать (правки пользователя
    /// 2026-10-03 и 2026-10-04; прежде глиф проявлялся за 240 мс). Шаг 45 мс по буквам
    /// и пауза 160 мс перед словом — «Поиск — по — всему»: слегка ручной набор, а не
    /// ровная лента (правки пользователя 2026-10-05: паузы между словами, затем «чуть
    /// медленнее» — было 30 и 120). Вся строка — ~0.9 с; волну попросили видимой,
    /// она ничего не блокирует и гаснет мгновенно.
    static let focusedWave = HeadlineWave.typing(SearchPill.focusedPlaceholderText, stagger: 0.045, pause: 0.16)
    /// Та же печать для подсказки агентского поиска: паузы — по её словам.
    static let agentFocusedWave = HeadlineWave.typing(SearchPill.agentPlaceholderText, stagger: 0.045, pause: 0.16)
    /// С «уменьшением движения» — без волны: строка проявляется целиком, прозрачностью
    /// за 250 мс (как было до волны).
    static let focusedReducedFade: Double = 0.25
}

/// Плейсхолдеры поиска: подмена со сдвигом на 4pt, уход и приход разведены по времени.
///
/// Карусели больше нет. Вертикальная лента прокручивала все три фразы разом и
/// читалась как механизм — было видно, что за кадром едет лишний текст.
///
/// **Одна строка, три фазы, а не две вью с `transition`.** Через переход это не
/// собирается: SwiftUI ставит уход и приход в одну транзакцию, и обе фразы
/// оказываются полупрозрачными в одном кадре — тот самый нахлёст. Собственная
/// анимация на половинках `.asymmetric` этого не лечит: задержка у вставки
/// сдвигает старт, но уходящая вью всё равно живёт в дереве рядом с приходящей.
/// Поэтому фраза здесь **одна**, а смена — последовательность: уехала вниз и погасла →
/// текст подменился, пока прозрачность 0 → выехала сверху и проявилась.
private struct SearchPlaceholderTicker: View {
    var isPaused: Bool
    var phrases: [String] = Self.phrases
    /// Цвет фраз — Fill/Seven макета поля (`8414:4804`); у Алисы свой.
    var color: Color = .fillSeven

    /// Где строка находится сейчас. `.above` и `.below` — одно и то же невидимое
    /// состояние, отличаются только стороной, с которой строка входит и выходит.
    private enum Phase {
        case above, visible, below
    }

    /// Ход подмены — движение декоративное: оно ничего не объясняет, только
    /// намекает на смену фразы. При включённом «уменьшении движения» его надо
    /// убрать, но не гасить подмену целиком: смена помогает понять, что текст
    /// изменился, и остаётся.
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// По фразе на сервис и «Найти» — текст пользователя 2026-10-31 (прежде «Хочу …»
    /// макета `8414:4804`). Троеточие дописывает `phrase`.
    static let phrases = [
        "Послушать",
        "Посмотреть",
        "Почитать",
        "Найти",
    ]

    /// С Люменом в поле — разговор с ним (правка пользователя 2026-10-16).
    static let lumenPhrases = [
        "Обсудить кино",
        "Посоветовать музыку",
        "Найти книгу",
    ]

    /// С Алисой в поле — что она умеет с музыкой, кино и книгами (первая фраза —
    /// из макета `3411:36981`, остальные выбраны пользователем 2026-12-24).
    static let alisaPhrases = [
        "Обсудить кино",
        "Выбрать фильм",
        "Изучить жанр",
        "Вспомнить сюжет",
        "Найти цитату",
        "Понять концовку",
    ]

    @State private var activeIndex = 0
    @State private var phase: Phase = .visible

    var body: some View {
        phrase(phrases[activeIndex % phrases.count])
            .opacity(phase == .visible ? 1 : 0)
            .offset(y: offsetY)
            .frame(height: SearchPlaceholderMotion.lineHeight, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            // Клипа нет: он срезал бы те самые 4pt хода. Границу держит капсула поля.
            .task(id: isPaused) {
                guard !isPaused else {
                    // Пауза застаёт строку в любой фазе, в том числе в невидимой.
                    // Без сброса плейсхолдер так и остался бы пустым.
                    var instant = Transaction()
                    instant.disablesAnimations = true
                    withTransaction(instant) { phase = .visible }
                    return
                }
                await runPlaceholderLoop()
            }
    }

    private var offsetY: CGFloat {
        switch phase {
        case .above: -travel
        case .visible: 0
        case .below: travel
        }
    }

    private var travel: CGFloat {
        reduceMotion ? 0 : SearchPlaceholderMotion.travel
    }

    /// Троеточие статичное: набегающие точки читались как индикатор загрузки —
    /// будто поле думает, — хотя ничего не происходит.
    private func phrase(_ text: String) -> some View {
        Text(text + "...")
            // Text L・18/Semibold — макет поля (`8414:4804`).
            .plusText(.textL, .semibold)
            .foregroundStyle(color)
            // Длинная фраза в узком поле (чип справа) не переносится на вторую строку.
            .lineLimit(1)
    }

    private func runPlaceholderLoop() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: ActionBarMotion.placeholderInterval)
            guard !Task.isCancelled else { return }

            withAnimation(SearchPlaceholderMotion.swapOut) { phase = .below }
            try? await Task.sleep(for: SearchPlaceholderMotion.swapOutDuration)
            guard !Task.isCancelled else { return }

            // Подмена текста и переброс на исходную позицию — строго без анимации:
            // иначе строка проедет снизу вверх через всё поле, а видно этого быть
            // не должно, она в этот момент прозрачная.
            var instant = Transaction()
            instant.disablesAnimations = true
            withTransaction(instant) {
                activeIndex = (activeIndex + 1) % phrases.count
                phase = .above
            }

            try? await Task.sleep(for: SearchPlaceholderMotion.swapGap)
            guard !Task.isCancelled else { return }
            withAnimation(SearchPlaceholderMotion.swapIn) { phase = .visible }
        }
    }
}

// MARK: - Назад

/// Появление и уход креста при наборе: сильный ease-out за 250 мс (правка
/// пользователя 2026-10-03; первая версия — 200).
private enum SearchClearMotion {
    static let fade: Animation = .timingCurve(0.23, 1, 0.32, 1, duration: 0.25)
}

/// Кнопка «Назад» в поиске — стеклянный круг 60 со стрелкой влево (`2385:34087`,
/// `close button`). Живёт в дереве всегда: вне поиска её зона нулевой ширины, а сама
/// кнопка уехала за левую кромку экрана — зеркально тому, как плеер в фокусе уезжает
/// за правую. Так она выдвигается и прячется тем же морфом бара, без вставки по `if`.
private struct SearchBackButton: View {
    let layout: ActionBarLayout
    let action: () -> Void

    var body: some View {
        // Кастомная (круг 60 — высота бара, вне шкалы ДС), но хаптика и просадка — как
        // у кнопок ДС (правка пользователя 2026-10-17).
        Button {
            PlayerHaptics.tap()
            action()
        } label: {
            // Тот же глиф, что у шевронов, — без отзеркаливания он и есть «назад».
            // Белый 100 %, как крест, — действие; приглушена только лупа (макет поля
            // `8414:4822`, цвета поправлены пользователем 2026-10-31).
            Image("iconDropleft")
                .renderingMode(.template)
                .resizable()
                .frame(width: ActionBarGeometry.searchIconBox, height: ActionBarGeometry.searchIconBox)
                .foregroundStyle(Color.fillOne)
                .frame(width: ActionBarGeometry.backButtonSize, height: ActionBarGeometry.backButtonSize)
                .glassPill()
                .contentShape(Circle())
        }
        .buttonStyle(PressScaleButtonStyle())
        .accessibilityLabel("Назад")
        .opacity(layout.showsBack ? 1 : 0)
        .offset(x: layout.showsBack ? 0 : -(ActionBarGeometry.backButtonSize + layout.screenMargin))
        // Зона растёт вместе с выездом кнопки; кнопка прижата к её правому краю
        // и в нулевой зоне целиком за кромкой.
        .frame(width: layout.backWidth, alignment: .trailing)
        .allowsHitTesting(layout.showsBack)
    }
}

// MARK: - Trailing slot

/// Клип правой зоны: режем **только по левой кромке**, вправо и по вертикали — никогда.
/// Одно правило на все режимы и все состояния, без параметров и без ветвлений.
///
/// Почему именно так:
/// - по левой кромке резать надо: уходящий чип кино (AABB 91.552) в сжатой зоне
///   вылезал бы на поле поиска;
/// - вправо резать нельзя: при фокусе плеер уезжает за кромку экрана, и клип
///   по зоне обрезал бы его задолго до неё;
/// - по вертикали резать нельзя: AABB повёрнутого чипа книги 62.9pt выше зоны 60pt.
///
/// Здесь был параметр `relief` — и это был баг. `Shape` с `EmptyAnimatableData`
/// не интерполируется, и SwiftUI держал **старое** значение фигуры всю анимацию.
/// В `.book` клип в покое распущен, поэтому уезд работал; в `.music` и `.movie`
/// он в покое тугой — и всю анимацию фокуса резал уезжающий плеер по кромке зоны.
/// Отсюда жалоба «правый паддинг обрезает киноплеер, а с книгой всё хорошо».
private struct TrailingClipShape: Shape {
    /// Запас, на который клип уходит вправо и по вертикали. Заведомо больше
    /// и высоты бара, и уезда 120 + поля 16, и любого чипа.
    private static let overshoot: CGFloat = 2000

    func path(in rect: CGRect) -> Path {
        Path(CGRect(
            x: rect.minX,
            y: rect.minY - Self.overshoot,
            width: rect.width + Self.overshoot,
            height: rect.height + Self.overshoot * 2
        ))
    }
}

private struct TrailingSlot: View {
    @Environment(ActionBarState.self) private var actionBar
    /// Стопка плееров над баром — открывается долгим нажатием на компактный плеер.
    @Environment(PlayerStackState.self) private var playerStack
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #if DEBUG
    @Environment(\.chromeLayer) private var chromeLayer
    #endif
    let layout: ActionBarLayout
    /// Компактный плеер вжат пальцем — и держится вжатым, пока палец ведёт по вееру
    /// (правка пользователя 2026-11-07). Один отклик на всю зону: у круга своего нет,
    /// а свой у чипа отпускал, едва палец уходил вверх к вееру.
    @State private var isCompactPressed = false
    @State private var compactPressedAt = ContinuousClock.now
    @State private var compactRelease: Task<Void, Never>?

    var body: some View {
        // Каждый слой получает ширину зоны сам (`zoneWidth`), и это несущее правило.
        // Иначе `ZStack` берёт размер по самому широкому ребёнку — а в зоне лежат все
        // три плеера разом, включая чип кино 91.5 с нулевой прозрачностью. Мини-плеер
        // с `maxWidth: .infinity` растягивался по нему: вместо круга 60 выходила
        // капсула 91.5, обрезанная кромкой экрана (жалоба пользователя 2026-08-29).
        //
        // Выравнивание по левой кромке — там же: чип, который шире зоны, обязан
        // вылезать вправо, где `TrailingClipShape` ничего не режет, а не влево.
        ZStack(alignment: .leading) {
            if let music = actionBar.music {
                MiniPlayerPill(
                    item: music,
                    trackInfoOpacity: layout.trackInfoOpacity,
                    progressOpacity: layout.progressOpacity,
                    progress: actionBar.musicClock,
                    isPlaying: actionBar.isMusicPlaying,
                    isLiked: actionBar.isMusicLiked,
                    onTogglePlay: { actionBar.toggleMusicPlayback() },
                    onToggleLike: { actionBar.toggleMusicLike() },
                    // Из круга разворачиваем плеер в баре, из широкой пилюли —
                    // открываем полноэкранный (правило пользователя 2026-08-29).
                    // Полноэкранный из круга не открываем: круг — это свёрнутый
                    // плеер, и первый тап обязан его развернуть.
                    onExpand: {
                        // Отпускание после долгого нажатия — не тап.
                        guard !playerStack.blocksBar else { return }
                        if layout.isMiniPlayerCompact {
                            // Разворот круга — отклик как у кнопок плеера (правка пользователя 2026-10-10).
                            PlayerHaptics.tap()
                            actionBar.expandMiniPlayer()
                        } else {
                            actionBar.openMusicPlayer()
                        }
                    },
                    // Оттяг вверх — большой плеер и из круга (просьба пользователя 2026-10-31):
                    // тап разворачивает круг, свайп открывает плеер.
                    onPullUp: {
                        // Палец ведут от круга вверх к стопке плееров — это не оттяг.
                        guard !playerStack.blocksBar else { return }
                        actionBar.openMusicPlayer()
                    },
                    // Свайп вбок — смена трека, только у развёрнутой пилюли (PRD общего поиска).
                    swipesTracks: layout.showMiniPlayer && !layout.isMiniPlayerCompact && !layout.isRaised,
                    isShown: layout.showMiniPlayer,
                    isPullSuspended: playerStack.blocksBar
                )
                .zoneWidth(layout)
                // Пока круг стопки едет на его место, свой круг бара спрятан (`hidesBarMusic`).
                .blurReplaceLayer(layout.showMiniPlayer && !playerStack.hidesBarMusic)
            }

            // Чипы — «продолжить читать» и «продолжить смотреть»: тап открывает
            // читалку и киноплеер (в макете они и нарисованы развёрнутыми
            // именно под этот переход).
            if let book = actionBar.book {
                ChipButton(title: book.title, shouldFire: { !playerStack.blocksBar }, action: { actionBar.read(book) }) {
                    BookChip(cover: book.cover, aspect: actionBar.bookCoverAspect)
                }
                .zoneWidth(layout)
                .blurReplaceLayer(layout.showBookChip)
            }

            if let movie = actionBar.movie {
                ChipButton(title: movie.title, shouldFire: { !playerStack.blocksBar }, action: { actionBar.watch(movie) }) {
                    MovieChip(still: movie.still)
                }
                .zoneWidth(layout)
                .blurReplaceLayer(layout.showMovieChip)
            }
        }
        // Ширина зоны — всегда число, поэтому она интерполируется от кадра к кадру
        // и не может «поделить бар» с гибким полем поиска.
        //
        // `alignment: .leading` — не косметика, а лечение: в зоне лежат все три плеера
        // разом (мини-плеер, чип книги, чип кино), неактивные с нулевой прозрачностью,
        // и `ZStack` берёт размер по самому широкому из них — чип кино 91.5. Когда зона
        // уже его (круг 60), `frame` по умолчанию **центрирует** переросток и уводит
        // содержимое влево на половину разницы, где его срезает `TrailingClipShape`.
        // Так и получался «обрезанный слева кавер» — но только у тех, у кого payload
        // кино или книги вообще есть, поэтому ловилось не всегда (жалоба 2026-08-29).
        // Вжатие — как у круглых кнопок, от центра зоны: в компакте плеер занимает её целиком.
        .scaleEffect(isCompactPressed ? PressMotion.buttonScale : 1)
        .frame(width: layout.trailingWidth, alignment: .leading)
        .frame(height: PlusMetrics.actionBarHeight)
        // Долгое нажатие на компактный плеер — стопка остальных плееров над баром
        // (`PlayerStackState`). Распознаватель живёт и после открытия стопки, пока палец
        // на экране: он ведёт палец по стопке к плееру, отпускание выбирает или закрывает.
        .gesture(PlayerStackHold(
            // Нажатие отзывается у любого компактного плеера; веер — только если есть что
            // показать (`canOpenStack`, проверка в `openStack`).
            isEnabled: (isCompactShown && playerStack.acceptsHold) || playerStack.isHoldActive,
            onPress: setCompactPressed,
            onHold: openStack,
            onMove: { playerStack.hover(at: $0) },
            onEnd: { playerStack.release(at: $0, bar: actionBar, reduceMotion: reduceMotion) }
        ))
        // VoiceOver: провести пальцем по стопке нечем — плееры стопки стоят действиями
        // компактного плеера, по названию айтема; выбор — тем же кодом, что палец.
        .accessibilityActions {
            if canOpenStack {
                ForEach(PlayerStackState.kinds(of: actionBar).others, id: \.self) { kind in
                    if let title = PlayerStackState.title(of: kind, in: actionBar) {
                        Button(title) { pickFromStack(kind) }
                    }
                }
            }
        }
        #if DEBUG
        // `-debugPlayerStack open|music|book|movie` — стопка плееров без пальца: через 3 с
        // после запуска открывается тем же кодом, что долгое нажатие, и через 1.5 с выбирает
        // названный плеер тем же кодом, что отпускание пальца на нём; `open` — через 3 с
        // закрывается, как отпускание мимо.
        .task {
            guard chromeLayer == nil,
                  let value = UserDefaults.standard.string(forKey: "debugPlayerStack") else { return }
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            guard openStack() else {
                NSLog("[stack] нечего показать: режим %@, других плееров нет", actionBar.mode.rawValue)
                return
            }
            let kind: PlayerStackKind? = switch value {
            case "music": .music
            case "book": .book
            case "movie": .movie
            default: nil
            }
            try? await Task.sleep(for: .seconds(kind == nil ? 3 : 1.5))
            guard !Task.isCancelled else { return }
            if let kind { playerStack.select(kind, bar: actionBar, reduceMotion: reduceMotion) }
            playerStack.release(at: nil, bar: actionBar, reduceMotion: reduceMotion)
        }
        #endif
        #if DEBUG
        // `-debugBarProbe 1` — надпись поверх правой зоны: заказанная ширина, реальная
        // отрисованная и режим. Отвечает на вопрос, разъехались ли состояние и геометрия:
        // на скриншоте сломанного плеера это видно сразу, а гадать по картинке нельзя.
        // Замер здесь ни на что не влияет — он в overlay и в раскладку не возвращается.
        .overlay(alignment: .topLeading) {
            if UserDefaults.standard.bool(forKey: "debugBarProbe") {
                GeometryReader { proxy in
                    Text("\(actionBar.mode.rawValue) w\(Int(layout.trailingWidth.rounded()))→\(Int(proxy.size.width.rounded()))\(layout.isRaised ? " up" : "")")
                        .plusText(.textXS, .semibold)
                        .monospacedDigit()
                        .foregroundStyle(Color.systemBrightRed)
                        .fixedSize()
                        .offset(y: -12)
                }
            }
        }
        #endif
        // Уезд вправо за кромку экрана при фокусе поиска — плеер не исчезает рывком,
        // а уходит из бара. Без `opacity`: гашение по пути превращало уезд в
        // растворение над правым полем, до кромки экрана плеер не доезжал.
        // Режет его теперь сама кромка, а поле экрана он проходит насквозь —
        // поэтому в escape входит и оно.
        .offset(x: layout.isRaised ? ActionBarGeometry.trailingEscape + layout.screenMargin : 0)
        // Уехавший плеер остаётся живым в дереве — гасим хит-тест явно.
        .allowsHitTesting(!layout.isRaised)
        // Клип без ветвления. `.if(...)` переключал ветку `_ConditionalContent`:
        // SwiftUI удалял ВСЮ правую зону (она переставала участвовать в раскладке,
        // замирала в последней геометрии и гасла) и вставлял новую, рождённую уже
        // с offset(x: 120) и opacity 0. Поэтому плеер не ехал ни вверх, ни вправо.
        .clipShape(TrailingClipShape())
        // Бывший HStack(spacing:): как padding зазор интерполируется, а spacing прыгал.
        .padding(.leading, layout.gap)
        // Правое поле экрана — часть правой зоны, а не бара: см. комментарий в `ActionBarView`.
        .padding(.trailing, layout.screenMargin)
    }

    /// На месте плеера в баре — компакт: круг музыки, чип книги или кино. Не в поиске
    /// и не под открытым плеером.
    private var isCompactShown: Bool {
        !layout.isRaised && actionBar.contentPlayer == nil
            && (layout.isMiniPlayerCompact || layout.showBookChip || layout.showMovieChip)
    }

    /// Вжатие — сразу под пальцем; отпускание — не раньше `PressMotion.minimumHold`
    /// от вжатия, как у кнопок (`PressScaleButtonStyle`). Своими транзакциями: морф бара
    /// в том же апдейте (тап по кругу его разворачивает) едет своей кривой.
    private func setCompactPressed(_ pressed: Bool) {
        compactRelease?.cancel()
        if pressed {
            compactPressedAt = .now
            withAnimation(PressMotion.pressIn) { isCompactPressed = true }
            if canOpenStack { PlayerStackHaptics.prepare() }
            return
        }
        let left = PressMotion.minimumHold - (ContinuousClock.now - compactPressedAt)
        guard left > .zero else {
            withAnimation(PressMotion.release) { isCompactPressed = false }
            return
        }
        compactRelease = Task { @MainActor in
            try? await Task.sleep(for: left)
            guard !Task.isCancelled else { return }
            withAnimation(PressMotion.release) { isCompactPressed = false }
        }
    }

    /// Стопку открывает только компактный плеер — круг музыки, чип книги или кино — и
    /// только если есть что показать над ним. Не в поиске и не под открытым плеером.
    private var canOpenStack: Bool {
        guard !layout.isRaised, actionBar.contentPlayer == nil else { return false }
        let kinds = PlayerStackState.kinds(of: actionBar)
        return kinds.current != nil && !kinds.others.isEmpty
    }

    /// Состав — на момент удержания: бар мог смениться, пока палец стоял.
    private func openStack() -> Bool {
        guard canOpenStack, playerStack.acceptsHold else { return false }
        let kinds = PlayerStackState.kinds(of: actionBar)
        playerStack.open(kinds.others, from: kinds.current)
        return true
    }

    /// Выбор без пальца (VoiceOver): веер раскрывается и сразу отдаёт плеер.
    private func pickFromStack(_ kind: PlayerStackKind) {
        guard openStack() else { return }
        playerStack.select(kind, bar: actionBar, reduceMotion: reduceMotion)
        playerStack.release(at: nil, bar: actionBar, reduceMotion: reduceMotion)
    }
}

// MARK: - Mini player

/// Вращение обложки с инерцией: диск подхватывает не мгновенно и после паузы
/// докатывается, как маховик.
///
/// Скорость релаксирует к цели с постоянной времени τ, и у этого дифура есть
/// аналитический интеграл — поэтому **угол остаётся чистой функцией от времени**:
/// ```
/// ω(t) = ω_T + (ω₀ − ω_T)·e^(−t/τ)
/// θ(t) = θ₀ + ω_T·t + (ω₀ − ω_T)·τ·(1 − e^(−t/τ))
/// ```
/// Это принципиально. В MusicPlayer инерция сделана покадровым lerp скорости
/// с записью трёх `@State` на каждом кадре — такой приём здесь замыкает цикл
/// перерисовки и вешает рендер. Плюс покадровый lerp
/// зависит от частоты кадров: коэффициент 0.04 даёт τ 0.41с на 60Гц и 0.20с
/// на 120Гц, то есть на ProMotion инерция вдвое резче — это баг, а не тюнинг.
///
/// На смене фазы снимается снапшот **и угла, и скорости**, поэтому стык гладкий
/// по производной: play/pause можно дёргать посреди разгона, ветвлений
/// «разгон/торможение» в формуле нет вообще.
private struct CoverSpin {
    /// θ₀ — угол на старте текущей фазы
    var base: Double = 0
    /// ω₀ — скорость на старте текущей фазы, °/с
    var speed: Double = 0
    /// ω_T — к какой скорости фаза стремится
    var target: Double = 0
    /// τ текущей фазы
    var tau: Double = ActionBarMotion.coverSpinDown
    var anchor: Date = .distantPast

    private func elapsed(_ date: Date) -> Double {
        max(0, date.timeIntervalSince(anchor))
    }

    func degrees(at date: Date) -> Double {
        let t = elapsed(date)
        let decay = exp(-t / tau)
        return (base + target * t + (speed - target) * tau * (1 - decay))
            .truncatingRemainder(dividingBy: 360)
    }

    func velocity(at date: Date) -> Double {
        target + (speed - target) * exp(-elapsed(date) / tau)
    }

    /// Движение ещё видно: либо фаза разгонная, либо диск не докатился.
    func isMoving(at date: Date) -> Bool {
        target > 0 || abs(velocity(at: date)) > ActionBarMotion.coverSpinEpsilon
    }

    /// Угол, на котором диск встанет: предел θ при t → ∞ на нулевой цели.
    /// Известен аналитически, поэтому выбег не нужно доигрывать кадрами.
    var restingDegrees: Double {
        (base + (speed - target) * tau).truncatingRemainder(dividingBy: 360)
    }

    /// Когда остаточная скорость упадёт ниже порога. Считается заранее — по ней
    /// `TimelineView` выключается ровно один раз, а не опрашивается каждый кадр.
    var settleDate: Date? {
        guard target == 0, speed > ActionBarMotion.coverSpinEpsilon else { return nil }
        return anchor.addingTimeInterval(tau * log(speed / ActionBarMotion.coverSpinEpsilon))
    }

    /// Идемпотентно: повторный вызов с той же целью фазу не перезапускает.
    mutating func set(spinning: Bool, at date: Date = .now) {
        let next = spinning ? ActionBarMotion.coverDegreesPerSecond : 0
        guard next != target else { return }
        // Снимаем обе величины ДО смены параметров — иначе снапшот возьмётся
        // уже из новой фазы и угол прыгнет.
        base = degrees(at: date)
        speed = velocity(at: date)
        target = next
        tau = spinning ? ActionBarMotion.coverSpinUp : ActionBarMotion.coverSpinDown
        anchor = date
    }

    /// Диск докатился: фиксируем финальный угол и уходим в статику.
    mutating func settle() {
        base = restingDegrees
        speed = 0
        target = 0
    }
}

/// Не `private`: тот же мини-плеер в компактном варианте живёт в читалке
/// (`BookReaderView`) — круг, который разворачивается в пилюлю.
struct MiniPlayerPill: View {
    let item: MusicNowPlaying
    let trackInfoOpacity: Double
    let progressOpacity: Double
    let progress: MusicClock
    let isPlaying: Bool
    let isLiked: Bool
    let onTogglePlay: () -> Void
    let onToggleLike: () -> Void
    let onExpand: () -> Void
    /// Ширина, по которой разложено содержимое. В баре рядом с пилюлей стоит круг
    /// поиска (286 на 402); в читалке круга нет, и в макете `2565:25233` пилюля 354 на 402.
    var expandedWidth: CGFloat = ActionBarGeometry.miniPlayerExpandedWidth
    /// Оттяг вверх за порог открывает большой плеер (просьба пользователя 2026-10-31) —
    /// как оттяг поля поиска открывает поиск; у пилюли и у круга. `nil` — оттяг без действия.
    var onPullUp: (() -> Void)? = nil
    /// Горизонтальный свайп листает очередь (PRD общего поиска): влево — следующий трек,
    /// вправо — предыдущий. Только у развёрнутой пилюли: у круга горизонталь свободна —
    /// в читалке ею круг выбрасывают.
    var swipesTracks = false
    /// Виден ли плеер (в баре — его слой не погашен). Показался на паузе — обложка с нуля:
    /// так её рисует круг стопки плееров (`PlayerStackMusicCircle`), и посадка круга
    /// из стопки в бар не дёргает картинку. Скрытый угол всё равно никто не видел.
    var isShown = true
    /// Палец держит стопку плееров над баром (`PlayerStackState`): его ведут вверх к ней,
    /// и оттяг пилюлю не тянет.
    var isPullSuspended = false

    /// Очередь, по которой листает свайп. Читается только в жесте и задачах, не в `body`:
    /// тик прогресса бара пилюлю не перерисовывает.
    @Environment(ActionBarState.self) private var actionBar
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Вращение обложки — см. `CoverSpin`.
    @State private var spin = CoverSpin()
    /// Крутится ли диск прямо сейчас (включая выбег). Отдельный флаг, а не
    /// производная от `isPlaying`: после паузы диск ещё докатывается.
    @State private var isSpinning = false
    /// Резина оттяга вверх — та же, что у поля поиска вне фокуса (`SearchPullConfig`, правки
    /// пользователя 2026-10-31): круг и пилюля чуть вытягиваются за пальцем вверх, нижняя
    /// кромка стоит, отпустили — возврат пружиной; за порогом — большой плеер. Вниз бар
    /// не тянется. В `@State`, а не в баре: запись на кадр жеста перерисовывает только пилюлю.
    @State private var pull: CGFloat = 0
    /// Хаптика порога уже отдана.
    @State private var tickArmed = false

    /// Ось жеста решается на его первом событии: вертикальный — оттяг к большому плееру,
    /// горизонтальный — смена трека; другой оси этот жест уже не отдаётся.
    @State private var dragAxis: Axis?
    /// Где был палец, когда ось определилась: полоса трогается без скачка на слоп
    /// распознавания и дальше идёт за пальцем 1:1.
    @State private var swipeOrigin: CGFloat = 0
    /// Сдвиг полосы за пальцем — transform. Пишется на кадр жеста в `@State` пилюли, как `pull`.
    @State private var dragX: CGFloat = 0
    /// Доезд сменённого трека — отдельным слагаемым: подхватили посреди доезда — он
    /// доигрывает своё, а палец ведёт полосу с нуля, без скачка на недоеханный остаток.
    @State private var landX: CGFloat = 0
    /// Второй трек полосы: под пальцем — сосед, после смены — уходящий. Стоит на шаг
    /// `swipePage` от текущего в сторону `companionSide`.
    @State private var companion: MusicNowPlaying?
    /// −1 слева, +1 справа, 0 — соседа в этом жесте ещё не искали.
    @State private var companionSide: CGFloat = 0
    /// Слот текущего трека, 0 или 1. На смене слоты меняются ролями: приходящий трек
    /// остаётся тем же вью, что ехал соседом, — без подмены картинки и блюра `trackSwap`.
    @State private var mainSlot = 0
    /// Поколение смены: завершение прежней анимации не трогает начатую после неё.
    @State private var swipeGeneration = 0
    /// Reduce Motion: полоса погашена, пока меняется трек.
    @State private var isSwipeFaded = false

    var body: some View {
        // Ширину пилюли задаёт родитель. Контент лежит в overlay, а не внутри —
        // иначе при сжатии до круга 60pt он распирал бы пилюлю изнутри
        // (обложка + подписи + кнопки требуют ~150pt), и клип резал бы её прямоугольником.
        Color.clear
            // Пол по ширине — круг 60. Пилюля режет свой контент капсулой, и если
            // родитель предложит меньше круга, капсула срежет обложку: пользователь
            // видел «полуовальный обрезанный кавер» после перехода из поисковой
            // выдачи (жалоба 2026-08-29). Предложить меньше родитель может дважды:
            // в фокусе поиска зона схлопывается в 0 (плеер уезжает за кромку), и
            // на любой ширине, где анимация зоны застряла между 0 и 60. Пол делает
            // обрезку невозможной в обоих случаях: в фокусе круг просто уезжает
            // целым, а левый вылет за зону срезает `TrailingClipShape`.
            .frame(minWidth: PlusMetrics.actionBarCompact, maxWidth: .infinity)
            .frame(height: PlusMetrics.actionBarHeight + stretch)
            .glassPill()
            .overlay(alignment: .leading) {
                MiniPlayerProgressFill(clock: progress)
                    // Заливка гаснет и приходит вместе с остальными внутренностями:
                    // на сужении она иначе доживает до круга полосой в полкруга.
                    // Своя кривая — только у прозрачности (`MiniPlayerContentFade`).
                    .modifier(MiniPlayerContentFade(opacity: progressOpacity))
            }
            .overlay(alignment: .leading) { content }
            .clipShape(Capsule(style: .continuous))
            .contentShape(Capsule(style: .continuous))
            // Рост — вокруг центра; сдвиг на половину держит кромку напротив пальца.
            // Место в раскладке — прежние 60: сосед по бару не едет.
            .offset(y: pull > 0 ? -stretch / 2 : stretch / 2)
            .frame(height: PlusMetrics.actionBarHeight)
            // simultaneousGesture: у сердца и play приоритет выше, обычный жест они бы перебили.
            .simultaneousGesture(dragGesture)
            // Тап по пилюле раскрывает полноэкранный плеер. Кнопки сердца и play
            // лежат выше по дереву и перехватывают касание сами.
            .onTapGesture(perform: onExpand)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(item.title), \(item.artist)")
            // Пилюля свернулась посреди свайпа или доезда — полоса на место.
            .onChange(of: swipesTracks) { _, swipes in
                if !swipes { settleSwipe() }
            }
            .onChange(of: isShown) { _, shown in
                if shown, !isPlaying, !isSpinning { spin = CoverSpin() }
            }
            .onChange(of: isPullSuspended) { _, suspended in
                guard suspended else { return }
                tickArmed = false
                if pull != 0 { withAnimation(SearchPullConfig.release) { pull = 0 } }
            }
            // Обложки соседей — заранее: под пальцем сосед въезжает уже с картинкой.
            .task(id: swipesTracks ? item.id : nil) {
                guard swipesTracks else { return }
                for step in [MusicTrackStep.next, .previous] {
                    guard let url = actionBar.neighborTrack(step)?.cover.remoteURL else { continue }
                    _ = await ArtworkLoader.shared.image(for: url)
                }
            }
            #if DEBUG
            // `-debugMiniSwipe <next|previous|cycle>` — свайп по развёрнутой пилюле без пальца,
            // тем же кодом, что жест (`debugSwipe`). Первый — через 3 с после разворота,
            // следующий шаг `cycle` — через 2 с после смены трека: задача перезапускается
            // на новом треке, чтобы жест видел свежий `item`.
            .task(id: swipesTracks ? item.id : nil) {
                guard swipesTracks, let step = MiniPlayerDebugSwipe.nextStep() else { return }
                try? await Task.sleep(for: .seconds(MiniPlayerDebugSwipe.isFirstStep ? 3 : 2))
                guard !Task.isCancelled else { return }
                MiniPlayerDebugSwipe.consumeStep()
                await debugSwipe(step)
            }
            #endif
    }

    private var stretch: CGFloat { abs(pull) * SearchPullConfig.heightLimit }

    /// Один жест на обе оси: ось решается на первом событии (`dragAxis`), поэтому оттяг
    /// и свайп друг другу не мешают. Меряется в глобальных координатах и стоит снаружи
    /// сдвигов: полоса, едущая под пальцем, не сбивает свой `translation`.
    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: SearchPullConfig.activation, coordinateSpace: .global)
            .onChanged { value in
                if dragAxis == nil {
                    let isHorizontal = abs(value.translation.width) > abs(value.translation.height)
                    dragAxis = isHorizontal ? .horizontal : .vertical
                    if isHorizontal { beginSwipe(at: value.translation.width) }
                }
                if dragAxis == .horizontal {
                    swipeChanged(value.translation.width - swipeOrigin)
                } else {
                    pullChanged(value)
                }
            }
            .onEnded { value in
                let axis = dragAxis
                dragAxis = nil
                if axis == .horizontal {
                    swipeEnded(value.translation.width - swipeOrigin, velocity: value.velocity.width)
                } else {
                    pullEnded(value)
                }
            }
    }

    // MARK: Оттяг вверх

    /// Оттяг за пальцем один в один, без анимации. Вверх за порог (или резким рывком) —
    /// большой плеер, на отпускании, как поиск у поля: порог и рывок — его же.
    private func pullChanged(_ value: DragGesture.Value) {
        guard !isPullSuspended else { return }
        let dy = value.translation.height
        // Кадры, где палец ушёл вбок сильнее, чем вверх, резину не тянут: в читалке
        // горизонталью выбрасывают круг, и его жест решает ось сам.
        guard abs(dy) > abs(value.translation.width) else { return }
        // Только вверх: бар стоит внизу, тянуть его вниз некуда — как поле поиска
        // вне фокуса (правка пользователя 2026-10-31).
        pull = dy < 0 ? SearchPullConfig.progress(travel: -dy) : 0
        if onPullUp != nil { updateTick(travel: -dy) }
    }

    private func pullEnded(_ value: DragGesture.Value) {
        tickArmed = false
        let travel = -value.translation.height
        let flick = -value.velocity.height >= SearchPullConfig.flickVelocity
            && travel >= SearchPullConfig.flickMinDistance
            && travel > abs(value.translation.width)
        if let onPullUp, pull > 0, travel >= SearchPullConfig.triggerDistance || flick {
            onPullUp()
        }
        guard pull != 0 else { return }
        withAnimation(SearchPullConfig.release) { pull = 0 }
    }

    // MARK: Свайп — смена трека

    /// Полоса трека — обложка с подписями, всё левее кнопок. Числом, от раскрытой ширины.
    private var trackLaneWidth: CGFloat {
        expandedWidth
            - ActionBarGeometry.miniPlayerPaddingLeading
            - ActionBarGeometry.miniPlayerPaddingTrailing
            - ActionBarGeometry.miniPlayerContentGap
            - ActionBarGeometry.miniPlayerActionsWidth
    }

    /// Шаг между треками полосы: когда приходящий встал на место, уходящий целиком
    /// за маской — слева за кромкой пилюли, справа за зазором перед кнопками.
    private var swipePage: CGFloat {
        trackLaneWidth + ActionBarGeometry.miniPlayerPaddingLeading + ActionBarGeometry.miniPlayerContentGap
    }

    private func beginSwipe(at translation: CGFloat) {
        swipeOrigin = translation
        // Подхватили посреди доезда прошлой смены — уходящий трек уже почти за маской.
        companion = nil
        companionSide = 0
    }

    /// Полоса за пальцем 1:1; сосед — с той стороны, где освобождается место: тянем
    /// влево — следующий справа. Соседа нет — сопротивление (`rubber`).
    private func swipeChanged(_ x: CGFloat) {
        guard swipesTracks else { return }
        let side: CGFloat = x < 0 ? 1 : -1
        if x != 0, side != companionSide {
            companion = actionBar.neighborTrack(x < 0 ? .next : .previous)
            companionSide = side
        }
        dragX = companion == nil ? MiniPlayerSwipeConfig.rubber(x) : x
        // Тик — только когда трек есть куда менять: резина без очереди молчит.
        if companion != nil { updateTick(travel: abs(x), threshold: swipeCommitDistance) }
    }

    /// Порог смены трека по ходу пальца.
    private var swipeCommitDistance: CGFloat {
        swipePage * MiniPlayerSwipeConfig.commitFraction
    }

    /// За порогом или резким рывком в сторону жеста — смена; рывок назад отменяет
    /// и дотянутый свайп. Иначе — возврат.
    private func swipeEnded(_ x: CGFloat, velocity: CGFloat) {
        // Тик порога уже отдан — на смене хаптики больше нет: одна на действие.
        let didTick = tickArmed
        tickArmed = false
        let side: CGFloat = x < 0 ? 1 : -1
        guard swipesTracks, x != 0, companion != nil, companionSide == side else {
            settleSwipe(velocity: velocity)
            return
        }
        let toward = x < 0 ? -velocity : velocity
        let isPast = abs(x) >= swipeCommitDistance
            && toward > -MiniPlayerSwipeConfig.flickVelocity
        let isFlick = toward >= MiniPlayerSwipeConfig.flickVelocity
            && abs(x) >= MiniPlayerSwipeConfig.flickMinDistance
        if isPast || isFlick {
            // Сменили рывком, не дойдя до порога, — тот же тик на отпускании.
            if !didTick { Self.thresholdTick() }
            commitSwipe(x < 0 ? .next : .previous, speed: max(0, toward))
        } else {
            settleSwipe(velocity: velocity)
        }
    }

    /// Стартовая скорость пружины в долях оставшегося пути за секунду — пружина
    /// подхватывает палец, а не трогается с места. Палец шёл от цели — ноль.
    private static func springVelocity(_ speed: CGFloat, distance: CGFloat) -> Double {
        guard distance > 0, speed > 0 else { return 0 }
        return min(Double(speed / distance), MiniPlayerSwipeConfig.springVelocityLimit)
    }

    /// Смена трека. Трек меняется сразу на отпускании — звук не ждёт доезда. Хаптику
    /// отдаёт жест (`swipeChanged`/`swipeEnded`): тик порога, у рывка — на отпускании.
    private func commitSwipe(_ step: MusicTrackStep, speed: CGFloat) {
        swipeGeneration += 1
        let generation = swipeGeneration
        if reduceMotion {
            // Полоса не едет: старый трек гаснет, новый проявляется — по очереди.
            withAnimation(MiniPlayerSwipeConfig.reducedFade) {
                isSwipeFaded = true
            } completion: {
                guard generation == swipeGeneration else { return }
                actionBar.stepTrack(step)
                // Новый трек — новым слотом: без кроссфейда `trackSwap` под проявлением.
                mainSlot = 1 - mainSlot
                dragX = 0
                companion = nil
                companionSide = 0
                DispatchQueue.main.async {
                    guard generation == swipeGeneration else { return }
                    withAnimation(MiniPlayerSwipeConfig.reducedFade) { isSwipeFaded = false }
                }
            }
            return
        }
        // Слоты меняются ролями в одном апдейте со сменой трека, и кадр не меняется
        // ни на пиксель: текущим становится вью соседа на его месте, соседом — уходящий.
        // Ход пальца переходит в доезд; недоеханный остаток прошлой смены (свайп поверх
        // доезда) не переносится — к этому моменту он почти весь выбран.
        let outgoing = item
        let side = companionSide
        actionBar.stepTrack(step)
        mainSlot = 1 - mainSlot
        landX = dragX + side * swipePage
        dragX = 0
        companion = outgoing
        companionSide = -side
        let velocity = Self.springVelocity(speed, distance: abs(landX))
        // Доезд — следующим апдейтом: в одном с перестановкой SwiftUI повёл бы сдвиг
        // от последнего отрисованного значения, а не от переставленного.
        DispatchQueue.main.async {
            guard generation == swipeGeneration else { return }
            withAnimation(.interpolatingSpring(
                duration: MiniPlayerSwipeConfig.landDuration,
                bounce: 0,
                initialVelocity: velocity
            )) {
                landX = 0
            } completion: {
                guard generation == swipeGeneration, dragAxis == nil else { return }
                companion = nil
                companionSide = 0
            }
        }
    }

    /// Не дотянули (или листать некуда) — полоса возвращается пружиной со скоростью
    /// пальца. Она же снимает незавершённую смену, если пилюля свернулась посреди неё.
    private func settleSwipe(velocity: CGFloat = 0) {
        swipeGeneration += 1
        let generation = swipeGeneration
        guard dragX != 0 || companion != nil || isSwipeFaded else { return }
        // Скорость к месту: палец уже вёл полосу назад — пружина продолжает его ход.
        let toward = dragX < 0 ? velocity : -velocity
        let spring = Animation.interpolatingSpring(
            duration: MiniPlayerSwipeConfig.settleDuration,
            bounce: MiniPlayerSwipeConfig.settleBounce,
            initialVelocity: Self.springVelocity(toward, distance: abs(dragX))
        )
        let release = {
            guard generation == swipeGeneration, dragAxis == nil else { return }
            companion = nil
            companionSide = 0
        }
        if reduceMotion {
            // Полоса стоит, пружина ведёт только тусклость (`laneOpacity` от `dragX`).
            withAnimation(spring) {
                dragX = 0
                isSwipeFaded = false
            } completion: { release() }
            return
        }
        // Ход пальца переходит в доезд: анимируется только `landX`, и прозрачность треков
        // считается от него на каждом кадре (`LaneSlide`) — идёт ровно за сдвигом.
        landX = dragX
        dragX = 0
        isSwipeFaded = false
        // Пружина — следующим апдейтом, как у смены трека (`commitSwipe`).
        DispatchQueue.main.async {
            guard generation == swipeGeneration else { return }
            withAnimation(spring) { landX = 0 } completion: { release() }
        }
    }

    #if DEBUG
    /// Отладочный свайп — те же `swipeChanged` и `swipeEnded`, что у жеста: палец уходит
    /// на 40 pt и через 0.15 с отпускается рывком.
    private func debugSwipe(_ step: MusicTrackStep) async {
        let x: CGFloat = step == .next ? -40 : 40
        beginSwipe(at: 0)
        swipeChanged(x)
        try? await Task.sleep(for: .milliseconds(150))
        swipeEnded(x, velocity: x * 20)
    }
    #endif

    /// Тик на пересечении порога — тот же, что у поля поиска: вверх — порог большого
    /// плеера, вбок — порог смены трека (правка пользователя 2026-11-02). Вернули палец
    /// за порог с запасом гистерезиса — тик взводится заново.
    private func updateTick(travel: CGFloat, threshold: CGFloat = SearchPullConfig.triggerDistance) {
        if travel >= threshold, !tickArmed {
            tickArmed = true
            Self.thresholdTick()
        } else if travel < threshold - SearchPullConfig.triggerHysteresis {
            tickArmed = false
        }
    }

    private static func thresholdTick() {
        UIImpactFeedbackGenerator(style: .medium)
            .impactOccurred(intensity: SearchPullConfig.tickHapticIntensity)
    }

    /// Два вложенных стека, а не один плоский: в макете зазор обложка↔тексты 8,
    /// а тексты↔кнопки 12. Плоский `HStack` держал 12 на обоих и уводил левый край
    /// подписей на 4pt вправо (замер: 66.3 от кромки пилюли против 62 в макете).
    private func startSpinPhase(_ playing: Bool) {
        spin.set(spinning: playing)
        if spin.isMoving(at: .now) { isSpinning = true }
    }

    private var content: some View {
        HStack(spacing: ActionBarGeometry.miniPlayerContentGap) {
            trackLane
            actions
                .modifier(MiniPlayerContentFade(opacity: trackInfoOpacity))
        }
        .padding(.leading, ActionBarGeometry.miniPlayerPaddingLeading)
        .padding(.trailing, ActionBarGeometry.miniPlayerPaddingTrailing)
        // Раскладка по раскрытой ширине, а не по текущей — см. `miniPlayerExpandedWidth`.
        // Сжатую пилюлю лишнее просто не видит: его срезает капсула.
        .frame(width: expandedWidth, alignment: .leading)
        // Флаг меняют и кнопка, и карточка витрины, и debug-прогон — слушаем сам флаг.
        .onChange(of: isPlaying) { _, playing in startSpinPhase(playing) }
        // Холодный старт: бар может подняться уже играющим.
        .task { startSpinPhase(isPlaying) }
        // Выбег после паузы доигрывается ровно до расчётной даты успокоения, после
        // чего `TimelineView` уходит из дерева и в покое не стоит ни одного тика.
        .task(id: spin.anchor) {
            guard let settle = spin.settleDate else { return }
            let wait = settle.timeIntervalSinceNow
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            guard !Task.isCancelled else { return }
            spin.settle()
            isSpinning = false
        }
    }

    /// Слот полосы: трек и сторона, где он стоит (0 — на месте).
    private struct LaneFace {
        let slot: Int
        let track: MusicNowPlaying
        let side: CGFloat
    }

    private var laneFaces: [LaneFace] {
        var faces = [LaneFace(slot: mainSlot, track: item, side: 0)]
        // Под Reduce Motion полоса не едет — второму треку негде стоять.
        if let companion, !reduceMotion {
            faces.append(LaneFace(slot: 1 - mainSlot, track: companion, side: companionSide))
        }
        return faces
    }

    /// Полоса трека: текущий и, пока палец тянет или трек доезжает, второй рядом.
    private var trackLane: some View {
        ZStack(alignment: .leading) {
            ForEach(laneFaces, id: \.slot) { face in
                trackFace(face.track)
                    .modifier(LaneSlide(
                        slide: landX + face.side * swipePage,
                        drag: dragX,
                        page: swipePage,
                        isStill: reduceMotion
                    ))
                    .accessibilityHidden(face.side != 0)
            }
        }
        .opacity(laneOpacity)
        .mask { laneMask }
    }

    /// Reduce Motion: полоса тускнеет за пальцем и гаснет на смене трека.
    private var laneOpacity: Double {
        guard reduceMotion else { return 1 }
        if isSwipeFaded { return 0 }
        let pulled = abs(dragX) / (swipePage * MiniPlayerSwipeConfig.commitFraction)
        return 1 - MiniPlayerSwipeConfig.reducedDim * Double(min(pulled, 1))
    }

    /// Полоса видна от кромки пилюли до кнопок: уходящий трек тает в зазоре перед
    /// сердцем, а не проезжает под ним. В покое маска ничего не режет — полоса кончается
    /// раньше градиента.
    private var laneMask: some View {
        HStack(spacing: 0) {
            Rectangle()
            LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                .frame(width: ActionBarGeometry.miniPlayerContentGap)
        }
        .padding(.leading, -ActionBarGeometry.miniPlayerPaddingLeading)
        .padding(.trailing, -ActionBarGeometry.miniPlayerContentGap)
        .padding(.vertical, -MiniPlayerSwipeConfig.maskBleed)
    }

    private func trackFace(_ track: MusicNowPlaying) -> some View {
        HStack(spacing: ActionBarGeometry.miniPlayerCoverGap) {
            cover(track)
            trackInfo(track)
                .modifier(MiniPlayerContentFade(opacity: trackInfoOpacity))
        }
    }

    /// Угол — общий у обоих треков полосы: приходящий доезжает уже повёрнутым, как
    /// крутился бы на месте, и диск продолжает без рывка.
    private func cover(_ track: MusicNowPlaying) -> some View {
        Group {
            if isSpinning {
                TimelineView(.animation) { timeline in
                    coverImage(track)
                        .rotationEffect(.degrees(spin.degrees(at: timeline.date)))
                }
            } else {
                coverImage(track)
                    .rotationEffect(.degrees(spin.base))
            }
        }
        .frame(width: PlusMetrics.miniPlayerCover, height: PlusMetrics.miniPlayerCover)
        .clipShape(Circle())
        .coverBorder(Circle())
    }

    private func coverImage(_ track: MusicNowPlaying) -> some View {
        ArtworkImage(source: track.cover)
            .scaledToFill()
    }

    /// Без зазора: в макете это два бокса по 16 подряд в контейнере ровно 32
    /// (`spacing: 2` разводил базовые линии на 18 вместо 16).
    private func trackInfo(_ track: MusicNowPlaying) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(track.title)
                .plusText(.textS, .medium)
                .foregroundStyle(Color.fillOne)
                .lineLimit(1)
            Text(track.artist)
                .plusText(.textS, .medium)
                .foregroundStyle(Color.fillSubtitle)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .trackSwap(id: track.id)
    }

    private var actions: some View {
        HStack(spacing: ActionBarGeometry.miniPlayerActionsGap) {
            likeButton
            playPauseButton
        }
        // В book/movie плеер остаётся в дереве прозрачным, а прозрачные вью всё равно
        // ловят тап — гасим хит-тест вместе с подписями.
        .allowsHitTesting(trackInfoOpacity == 1)
    }

    private var playPauseButton: some View {
        // `PlusButton` plain L; круг 48 — под отрицательным отступом, раскладка держит глиф 24.
        PlusButton(type: .plain, size: .l, accessibilityTitle: isPlaying ? "Пауза" : "Играть", haptic: .inAction) {
            UIImpactFeedbackGenerator(style: .light)
                .impactOccurred(intensity: ActionBarMotion.transportHapticIntensity)
            // Угол фиксируем в том же апдейте, что и смену флага, иначе кадр успеет
            // отрисоваться со старой базой. Сеттер идемпотентен — onChange отработает вхолостую.
            spin.set(spinning: !isPlaying)
            onTogglePlay()
        } icon: {
            PlayPauseGlyph(isPlaying: isPlaying, box: PlusButtonSize.l.iconBox)
        }
        .padding(-ActionBarGeometry.plainHitInset)
    }

    /// Лайк прямо из мини-плеера (просьба пользователя 2026-10-03) — отметка коллекции,
    /// как в полноэкранном плеере: «+» ↔ галочка или прежнее сердце (`CollectionIconStyle`);
    /// смена — тем же кросс-попом, что у play/pause.
    private var likeButton: some View {
        PlusButton(type: .plain, size: .l, accessibilityTitle: isLiked ? "Убрать из любимых" : "Нравится") {
            onToggleLike()
        } icon: {
            // Общий рисунок отметки коллекции (`LikeGlyph`) — эталон для всех мест.
            LikeGlyph(isLiked: isLiked, box: PlusButtonSize.l.iconBox)
        }
        .padding(-ActionBarGeometry.plainHitInset)
    }
}

#if DEBUG
/// Сценарий `-debugMiniSwipe`: шаги на процесс, общие для всех пилюль (бар, читалка).
/// `next` и `previous` — один свайп; `cycle` — дальше, дальше, назад, назад, трижды.
@MainActor
private enum MiniPlayerDebugSwipe {
    static var isFirstStep = true
    private static var steps: [MusicTrackStep]?

    /// Шаг снимается только перед самим свайпом: задачу, отменённую на ожидании
    /// (трек доиграл, пилюля свернулась), сценарий не теряет.
    static func nextStep() -> MusicTrackStep? {
        if steps == nil {
            steps = switch UserDefaults.standard.string(forKey: "debugMiniSwipe") {
            case "next": [.next]
            case "previous", "prev": [.previous]
            case "cycle": Array(repeating: [MusicTrackStep.next, .next, .previous, .previous], count: 3).flatMap { $0 }
            default: []
            }
        }
        return steps?.first
    }

    static func consumeStep() {
        guard steps?.isEmpty == false else { return }
        steps?.removeFirst()
        isFirstStep = false
    }
}
#endif

// MARK: - Progress

/// Заливка прогресса воспроизведения — отдельный слой под контентом (figma-actionbar §4.2).
/// Ширина задаётся масштабом, а не измерением: пилюль сам по себе анимирует ширину,
/// и любое чтение его размера замкнуло бы цикл раскладки. Форму даёт клип родителя.
private struct MiniPlayerProgressFill: View {
    let clock: MusicClock

    var body: some View {
        MusicProgressReader(clock: clock) { progress in
            Rectangle()
                .fill(Color.fillTen)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .scaleEffect(x: max(0, min(1, progress)), anchor: .leading)
        }
    }
}

/// Проявление и уход внутренностей пилюли своей кривой (`miniContentFade`) — **только
/// прозрачность**. `.animation(_:value:)` на них перехватывал всю транзакцию поддерева:
/// раскладка и сдвиг ехали за 0.2 с, а капсула — кривой морфа или обвязки, и в читалке,
/// где пилюля одновременно раскрывается и поднимается на 132 вместе с обвязкой,
/// содержимое обгоняло капсулу (жалоба пользователя 2026-10-17). Движение остаётся
/// родительским — внутренности едут ровно с капсулой.
private struct MiniPlayerContentFade: ViewModifier {
    let opacity: Double

    func body(content: Content) -> some View {
        content.animation(ActionBarMotion.miniContentFade) { $0.opacity(opacity) }
    }
}

/// Прогресс трека на кадре: пока он идёт — по `TimelineView`, плавно и линейно
/// (правка пользователя 2026-10-06: прежде полоса шагала на каждом тике), в покое —
/// опорой, и `TimelineView` уходит из дерева, как у вращения обложки. Внутрь — только
/// то, что рисует позицию: жесты снаружи, иначе смена ветки сбросила бы их на хвате.
struct MusicProgressReader<Content: View>: View {
    let clock: MusicClock
    @ViewBuilder let content: (Double) -> Content

    var body: some View {
        if clock.isAdvancing {
            TimelineView(.animation) { context in
                content(clock.progress(at: context.date))
            }
        } else {
            content(clock.anchor)
        }
    }
}

// MARK: - Chips

/// Нажимаемый чип: пресс-стейт стеклянных кнопок и хаптика «включить контент» —
/// та же, что у «Смотреть» и «Читать» на экранах сущностей.
private struct ChipButton<Label: View>: View {
    let title: String
    /// Читается в момент тапа: отпускание после долгого нажатия (стопка плееров) — не тап.
    var shouldFire: () -> Bool = { true }
    let action: () -> Void
    @ViewBuilder let label: () -> Label

    var body: some View {
        Button {
            guard shouldFire() else { return }
            UIImpactFeedbackGenerator(style: .medium)
                .impactOccurred(intensity: ShowcaseMotion.tapHapticIntensity)
            action()
        } label: {
            label()
        }
        // Вжатие рисует зона компакта (`TrailingSlot.isCompactPressed`): оно же держит чип
        // вжатым под веером плееров, а свой отклик кнопки дал бы двойной скейл.
        .buttonStyle(BareButtonStyle())
        .accessibilityLabel(title)
    }
}

/// Не `private`: тот же чип стоит в стопке плееров над баром (`PlayerStackOverlay`).
struct BookChip: View {
    let cover: ArtworkSource
    /// Пропорции обложки (`ActionBarState.bookCoverAspect`); `nil` — макетная ширина.
    let aspect: CGFloat?

    var body: some View {
        let coverSize = ActionBarGeometry.bookCoverSize(aspect: aspect)
        let chipSize = ActionBarGeometry.bookChipSize(aspect: aspect)
        // Карточка книги (`card / book`) со скруглением чипа из его макета.
        BookFigure(
            geometry: BookFigureGeometry(coverHeight: coverSize.height).cornerRadius(ActionBarGeometry.bookCoverRadius),
            coverWidth: coverSize.width
        ) {
            // Как у всех книг — `SkeletonArtwork`: заполнение у самой картинки внутри
            // обвязки обложки. `ArtworkImage(...).scaledToFill()` заполнял распорку обвязки
            // без своих пропорций — обложка растягивалась вширь и срезалась по бокам
            // («apien» вместо «Sapiens», жалоба пользователя 2026-11-07), и чип, хотя
            // и шёл шириной от обложки, читался кадрированным.
            SkeletonArtwork(source: cover)
        }
            .frame(width: chipSize.width, height: chipSize.height)
            .chromeGlass(RoundedRectangle(cornerRadius: ActionBarGeometry.bookChipRadius, style: .continuous))
            .rotationEffect(.degrees(ActionBarGeometry.chipRotation))
            .frame(width: ActionBarGeometry.bookChipAABBWidth(aspect: aspect), height: PlusMetrics.actionBarHeight)
    }
}

/// Не `private`: тот же чип стоит в стопке плееров над баром (`PlayerStackOverlay`).
struct MovieChip: View {
    let still: ArtworkSource

    var body: some View {
        ZStack {
            ArtworkImage(source: still)
                .scaledToFill()
                .frame(width: ActionBarGeometry.movieFrameSize.width, height: ActionBarGeometry.movieFrameSize.height)
                .clipShape(RoundedRectangle(cornerRadius: PlusRadius.bookChip, style: .continuous))
                .coverBorder(RoundedRectangle(cornerRadius: PlusRadius.bookChip, style: .continuous))
                .padding(ActionBarGeometry.movieChipPadding)
        }
        .frame(width: ActionBarGeometry.movieChipSize.width, height: ActionBarGeometry.movieChipSize.height)
        .chromeGlass(RoundedRectangle(cornerRadius: PlusRadius.movieChip, style: .continuous))
        .rotationEffect(.degrees(ActionBarGeometry.chipRotation))
        .frame(width: ActionBarGeometry.movieChipAABBWidth, height: PlusMetrics.actionBarHeight)
    }
}

// MARK: - Смена типа плеера

/// Слой одного из плееров: активный виден, остальные размыты и утоплены.
/// Повторяет нативный `BlurReplaceTransition`, но не удаляет вью из дерева —
/// ширина зоны продолжает морфиться на живом слое.
/// Порядок модификаторов взят из нативной реализации и переставлять его нельзя.
private struct BlurReplaceLayer: ViewModifier {
    let isActive: Bool

    func body(content: Content) -> some View {
        content
            .opacity(isActive ? 1 : 0)
            .blur(radius: isActive ? 0 : ActionBarMotion.swapBlurRadius, opaque: false)
            .scaleEffect(isActive ? 1 : ActionBarMotion.swapScale, anchor: .center)
            // Слой с нулевой прозрачностью всё ещё ловит тапы — гасим явно.
            .allowsHitTesting(isActive)
            .accessibilityHidden(!isActive)
    }
}

private extension View {
    func blurReplaceLayer(_ isActive: Bool) -> some View {
        modifier(BlurReplaceLayer(isActive: isActive))
    }

    /// Ширина правой зоны на самом слое. Даёт `ZStack`'у одинаковый размер всех
    /// детей: без неё стек берёт максимум по ним, и активный слой растягивается
    /// по неактивному соседу (см. комментарий в `TrailingSlot`).
    func zoneWidth(_ layout: ActionBarLayout) -> some View {
        frame(width: layout.trailingWidth, alignment: .leading)
    }
}




/// Маска поля поиска (правки пользователя 2026-10-31): у левого края, где UIKit режет
/// уехавший запрос, буквы прозрачные — среза не видно — и за `length` набирают полную
/// яркость. Кривая выпуклая: буквы долго остаются читаемыми и гаснут у самой кромки,
/// а не тускнеют всей полосой. Сила — от того, насколько запрос не влез: на первых пунктах
/// переполнения маска только намечается, а не включается разом. Запрос влезает — маска
/// сплошная и выходит за кадр поля: в круге поиска оно шириной ноль, и обрезанное по кадру
/// не получало фокус.
private struct SearchInputFade: View {
    let overflow: CGFloat

    /// Длина затухания от края поля.
    private static let length: CGFloat = 24
    /// За сколько пунктов переполнения маска набирает полную силу.
    private static let ramp: CGFloat = 12
    /// Видимость по полосе: t^0.6 — выпуклая, у края 0.
    private static let curve: [Double] = (0...8).map { pow(Double($0) / 8, 0.6) }

    var body: some View {
        let strength = Double(min(overflow / Self.ramp, 1))
        let stops = Self.curve.enumerated().map { index, visible in
            Gradient.Stop(
                color: .black.opacity(1 - strength * (1 - visible)),
                location: CGFloat(index) / CGFloat(Self.curve.count - 1)
            )
        }
        HStack(spacing: 0) {
            LinearGradient(stops: stops, startPoint: .leading, endPoint: .trailing)
                .frame(width: Self.length)
            Color.black
        }
        .padding(.vertical, -ActionBarGeometry.unmaskedInputBleed)
        .padding(.trailing, -ActionBarGeometry.unmaskedInputBleed)
    }
}


