import SwiftUI
import UIKit

/// Переключатели дебаг-меню: вид табов. Хранятся в `UserDefaults`; таббар живёт в нескольких
/// копиях, `@AppStorage` в `TabBarItem` подхватывает значение везде.
enum TabStyleDebug {
    /// Включён — глиф активного таба чисто белый (`fillOne`), без градиента и без свечения под
    /// тайлом. Выключен (по умолчанию) — макетный вид. Правка пользователя 2026-10-10.
    /// Только для плиток: в ряду с линзой активный глиф белый всегда.
    static let whiteActiveKey = "tabActiveWhite"

    /// Включён — табы без подписей, на освободившемся месте тайл крупнее
    /// (`TabBarGeometry.unlabeledScale`). Кадр кнопки, высота ряда и место action bar те же.
    /// Выключен — макетный вид с подписями. Задача пользователя 2026-12-22.
    static let labelsHiddenKey = "tabLabelsHidden"
    /// По умолчанию включён — в паре с линзой (решение пользователя 2026-12-22).
    static let labelsHiddenDefault = true

    /// Во сколько раз тайл крупнее макетного 40×40 — у плиток и у линзы `LiquidTabBar`.
    @MainActor
    static func tileScale(labelsHidden: Bool) -> CGFloat {
        labelsHidden ? TabBarGeometry.unlabeledScale : 1
    }

    /// Включён — вместо плиток ряд иконок с системной линзой Liquid Glass (`LiquidTabBar`):
    /// в покое под активной серая плитка, под пальцем и на смене таба она поднимается
    /// в стекло. Выключен — плитки, они же без системной линзы (`LiquidLens.isAvailable`).
    /// Задача пользователя 2026-12-22.
    static let liquidGlassKey = "tabLiquidGlass"
    /// По умолчанию включён (решение пользователя 2026-12-22).
    static let liquidGlassDefault = true
}

/// Тайминги и отдача таббара.
enum TabBarMotion {
    /// Одна анимация на все параметры таба: бордер тайла, заливка глифа, цвет лейбла,
    /// прозрачность и сдвиг свечения (решение 2026-08-22).
    ///
    /// Унаследованные от `BottomBarV2` MusicPlayer 0,42s вели там только цвет трёх иконок;
    /// здесь под ту же анимацию попадает свечение в 162pt, и на записи с симулятора оно
    /// заметно тянулось за мгновенной подменой контента таба. На 0,22s кроссфейд, наоборот,
    /// схлопывается в подмену: сдвиг свечения 7→11pt перестаёт читаться. 0,26s — нижняя
    /// граница, на которой переход ещё читается одним непрерывным движением.
    static let activation: Animation = .smooth(duration: 0.26)

    /// Свечение под иконкой проявляется дольше остального таба — 0.6s против 0.26
    /// (правка пользователя 2026-10-03: «появлялось плавнее, дольше»). Гаснет оно вместе
    /// с табом за 0.26s: старое свечение не должно висеть, пока загорается новое.
    static let glowAppear: Animation = .smooth(duration: 0.6)

    /// Смена «Моего» на обложку добавленного и обратно — по очереди: одно гаснет, сжимаясь,
    /// затем другое проявляется, вырастая (правка пользователя 2026-12-22). Прежде обе стороны
    /// менялись разом, растворяясь блюром.
    /// Всё вместе на пятую часть быстрее первого варианта (правка пользователя того же дня).
    static let peekHide: TimeInterval = 0.2
    /// Приход второй стороны: к этому моменту от первой осталось меньше десятой, и паузы
    /// с пустым местом между ними нет.
    static let peekHandoff: TimeInterval = 0.16
    static let peekShow: TimeInterval = 0.24
    /// Насколько сжата спрятанная сторона.
    static let peekHiddenScale: CGFloat = 0.6
    /// Обложка стоит под лёгким наклоном: вырастая, поворачивается к нему из прямой той же
    /// пружиной, уходя — выпрямляется (правка пользователя 2026-12-22).
    static let peekCoverTilt: Angle = .degrees(-8)

    static let peekHiding: Animation = .easeInOut(duration: peekHide)
    static let peekShowing: Animation = .easeOut(duration: peekShow).delay(peekHandoff)
    /// Обложка вырастает с лёгкой пружинкой, проскакивая свой размер на 4 %; проявляется
    /// раньше, чем доросла, — пружина видна целиком.
    static let peekCoverGrowing: Animation = .spring(duration: 0.36, bounce: 0.4).delay(peekHandoff)
    static let peekCoverAppearing: Animation = .easeOut(duration: 0.16).delay(peekHandoff)

    /// Хаптика тапа по табу — soft, как шаг карусели «Главной» (правка пользователя
    /// 2026-12-22: medium из MusicPlayer был тяжёлым).
    static let tapHapticIntensity: CGFloat = 0.7

    /// Отклик тапа по табу. Тот же — у верхних табов витрин (`ServiceTopNav`, правка
    /// пользователя 2026-10-04: «такие же, как в табах снизу»).
    @MainActor static func tapHaptic() {
        UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: tapHapticIntensity)
    }
}

/// Числа таббара, которых нет в `Tokens.swift`: каждое встречается ровно здесь
/// («токен ради единственного вызова не заводим»). Источник — figma-tabbar §2/§5/§6.
private enum TabBarGeometry {
    /// Общая непрозрачность неактивного глифа — `fill-opacity="0.9"` из его SVG
    /// (макет обновлён 2026-10-12; в §5 разведки было 0.7).
    static let inactiveGlyphOpacity: Double = 0.9

    /// Внутренние тени глифа — набор «service icon» `2004:9170` (глифы `2004:9175…9186`,
    /// `2004:9281/9356`, сердце `2463:79197/79223`); одни и те же у активных и неактивных.
    /// Значения — в координатах иконки 32×32, в тайле умножаются на `AppTab.glyphScale`.
    /// Радиус — σ из SVG-фильтра (stdDeviation), он же `radius` SwiftUI (конвенция проекта).
    /// Порядок как в макете: первая тень лежит под второй.
    /// Третий слой макета — inner shadow со spread 3.066 (y +0.511, белый 10 %) — в
    /// SVG-экспорте даёт ноль (dilate перекрывает исходник), поэтому не воспроизводим.
    static let glyphInnerShadows: [(opacity: Double, radius: CGFloat, y: CGFloat)] = [
        (0.1, 1.022, 1.022),
        (0.2, 0.511, -0.204),
    ]

    /// Обложка добавленного на табе «Моё» встаёт вместо тайла, в его габаритах: квадрат и
    /// круг — стороной тайла, постер и книга — его высотой (правка пользователя 2026-12-22;
    /// прежде миниатюра 24×24 / 20×28 лежала внутри тайла). Пропорции и скругления — от тех
    /// макетных миниатюр, в долях их высоты:
    /// - `2560:27996` Collection-album — 24×24, радиус 3 (так же рисуем трек и плейлист:
    ///   отдельных нод у них нет);
    /// - `2560:28006` Collection-artist — 24×24, круг (радиус 1000);
    /// - `2560:28002` Collection-book — 20×28, радиус 3 только справа (корешок слева прямой);
    /// - `2560:28004` Collection-movie — 20×28, радиус 3.
    /// Обложка — в долях стороны тайла: во весь тайл она была вдвое крупнее сердца, на месте
    /// которого встаёт (правка пользователя 2026-12-22).
    static let peekCoverShare: CGFloat = 0.75
    static let peekSquareRadius: CGFloat = 3.0 / 24
    static let peekPosterRadius: CGFloat = 3.0 / 28
    static let peekPosterAspect: CGFloat = 20.0 / 28
    static let peekBorderOpacity: Double = 0.08
    static let peekBorderWidth: CGFloat = PlusMetrics.hairline

    /// Бордер тайла: непрозрачность и толщина, неактивный → активный
    static let tileBorderOpacity: (inactive: Double, active: Double) = (0.04, 0.06)
    static let tileBorderWidth: (inactive: CGFloat, active: CGFloat) = (PlusMetrics.hairline, 0.733)

    /// Кадр спарка активного таба — макет `2004:9386`: бокс 80×67 с верхним левым
    /// углом на (−9.95, −8) от кнопки 60×62. По горизонтали центры совпадают
    /// (сдвиг 0.05pt — хвост округления в макете, не переносим), по вертикали
    /// центр макетного бокса выше центра кнопки на 5.5.
    static let sparkBaseSize = CGSize(width: 80, height: 67)
    /// Увеличение поверх макетного бокса (правка пользователя 2026-08-25):
    /// кадр растёт от **нижней кромки** вверх и в стороны — она остаётся там же,
    /// где стояла у макетного бокса.
    static let sparkScale: CGFloat = 1.15
    static var sparkSize: CGSize {
        CGSize(width: sparkBaseSize.width * sparkScale, height: sparkBaseSize.height * sparkScale)
    }
    /// Нижняя кромка макетного бокса: центр (−5.5 от центра кнопки) + полвысоты
    private static var sparkBaseBottom: CGFloat { -5.5 + sparkBaseSize.height / 2 }
    /// Центр увеличенного кадра пересчитан от неподвижной нижней кромки
    static var sparkCenterOffset: CGFloat { sparkBaseBottom - sparkSize.height / 2 }
    /// Ход загорания: неактивная позиция на 3pt ниже активной, подъём едва заметен
    /// (правка пользователя 2026-08-25; раньше 4 — дельта контейнера старого свечения).
    static let sparkRise: CGFloat = 3

    /// Вариант без подписей (`TabStyleDebug.labelsHiddenKey`): тайл 40 → 48, и всё его
    /// содержимое — глиф, внутренние тени, скругление, обложка на «Моём», свечение — растёт
    /// тем же числом. Толщина бордера прежняя. В кадре 60×62 тайл стоит по центру.
    static let unlabeledScale: CGFloat = 1.2

    /// Центр тайла от центра кнопки, когда под тайлом подпись: выше на половину
    /// «зазор 2 + строка 14».
    private static var labeledTileCenter: CGFloat {
        -(PlusMetrics.tabIconLabelGap + PlusTextSize.textXS.lineHeight) / 2
    }

    /// Центр свечения от центра кнопки. Без подписи оно держится за тайл — тот же сдвиг
    /// от его центра, в масштабе тайла, — иначе осталось бы у места, где стояла подпись.
    static func sparkOffset(labelsHidden: Bool) -> CGFloat {
        labelsHidden ? (sparkCenterOffset - labeledTileCenter) * unlabeledScale : sparkCenterOffset
    }
}

/// Хит-зоны табов (правка пользователя 2026-10-05): между кнопками 60×62 — пустые
/// зазоры, и тап мимо кнопки простреливал таббар в ленту под ним. Таб ловит палец
/// до середины зазора к соседям, крайние — до кромки экрана; по высоте — от низа бара
/// до низа экрана (зона home indicator — тоже таббар). Раскладка не едет: зона —
/// `contentShape` под отрицательным отступом, кадр кнопки остаётся 60×62.
@MainActor
private enum TabBarHitArea {
    /// Зазор между кнопками при space-between — от ширины экрана, а не замером ряда.
    static var gap: CGFloat {
        let count = CGFloat(AppTab.allCases.count)
        let free = PlusMetrics.screenWidth - 2 * PlusMetrics.screenMargin - count * PlusMetrics.tabItemWidth
        return max(0, free / (count - 1))
    }

    static func insets(for tab: AppTab) -> EdgeInsets {
        EdgeInsets(
            // padding-top ряда и зазор до бара: зона доходит до низа бара
            top: PlusChromeMetrics.tabsRowTopPadding + PlusChromeMetrics.actionBarToTabsGap,
            leading: tab == AppTab.allCases.first ? PlusMetrics.screenMargin : gap / 2,
            bottom: PlusChromeMetrics.chromeBottom,
            trailing: tab == AppTab.allCases.last ? PlusMetrics.screenMargin : gap / 2
        )
    }
}

private extension EdgeInsets {
    var negated: EdgeInsets {
        EdgeInsets(top: -top, leading: -leading, bottom: -bottom, trailing: -trailing)
    }
}

/// Ряд табов: 5 кнопок 60×62, поля 24, padding-top 4, распределение space-between
/// (figma-tabbar §2).
struct TabBarView: View {
    /// Таббар погашен и не ловит касаний — открыт поиск. Кривую даёт хозяин (`BottomChrome`),
    /// а прозрачность и касания — здесь: ряду с линзой их нельзя вешать снаружи
    /// (`LiquidTabBar.isHidden`).
    let isHidden: Bool
    @Environment(AppNavigationState.self) private var navigation
    @Environment(SearchState.self) private var search
    /// Чей это таббар: корня или экрана слоя фильма (`SearchNavigationSync`).
    @Environment(\.chromeLayer) private var chromeLayer
    @State private var debugPressed: AppTab?
    @AppStorage(TabStyleDebug.liquidGlassKey) private var liquidGlass = TabStyleDebug.liquidGlassDefault
    @AppStorage(TabStyleDebug.labelsHiddenKey) private var labelsHidden = TabStyleDebug.labelsHiddenDefault

    /// Ряд с линзой: сама вью шире ряда — от низа action bar до низа экрана, во всю ширину,
    /// — чтобы палец ловился на той же площади, что у плиток. Высота ряда прежняя.
    private var liquidRow: some View {
        Color.clear
            .overlay(alignment: .top) {
                LiquidTabBar(
                    activeTab: navigation.activeTab, labelsHidden: labelsHidden,
                    isPeeking: CollectionTabPeek.shared.item != nil, isHidden: isHidden, onSelect: select
                )
                .frame(width: PlusMetrics.screenWidth, height: LiquidTabBar.height)
                .offset(y: -PlusChromeMetrics.actionBarToTabsGap)
            }
            .accessibilityRepresentation {
                HStack(spacing: 0) {
                    ForEach(AppTab.allCases) { tab in
                        Button(tab.title) { select(tab) }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .accessibilityAddTraits(navigation.activeTab == tab ? .isSelected : [])
                    }
                }
            }
            .accessibilityHidden(isHidden)
    }

    @ViewBuilder
    private var row: some View {
        if liquidGlass, LiquidLens.isAvailable {
            liquidRow
        } else {
            tiles
                .opacity(isHidden ? 0 : 1)
                .allowsHitTesting(!isHidden)
        }
    }

    private var tiles: some View {
        HStack(spacing: 0) {
            ForEach(AppTab.allCases) { tab in
                let hit = TabBarHitArea.insets(for: tab)
                Button { select(tab) } label: {
                    TabBarItem(tab: tab, isActive: navigation.activeTab == tab)
                        .padding(hit)
                        .contentShape(.rect)
                        .padding(hit.negated)
                }
                .buttonStyle(PressScaleButtonStyle())
                // Имя таба — не от подписи: в варианте без подписей VoiceOver остался бы без него.
                .accessibilityLabel(tab.title)
                .scaleEffect(debugPressed == tab ? PressMotion.buttonScale : 1)
                .animation(debugPressed == tab ? PressMotion.pressIn : PressMotion.release, value: debugPressed)
                if tab != AppTab.allCases.last {
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(.horizontal, PlusMetrics.screenMargin)
        .padding(.top, PlusChromeMetrics.tabsRowTopPadding)
    }

    var body: some View {
        row
            .frame(height: PlusChromeMetrics.tabsRowHeight)
        // Страховка под зонами табов: тап в щель, которую они не накрыли, гасится здесь,
        // а не уходит в ленту под таббаром. Та же площадь — от низа бара до низа экрана.
        .background {
            Color.clear
                .contentShape(.rect)
                .onTapGesture {}
                .padding(.top, -PlusChromeMetrics.actionBarToTabsGap)
                .padding(.bottom, -PlusChromeMetrics.chromeBottom)
                .allowsHitTesting(!isHidden)
        }
        .task { await debugTapCycle() }
        #if DEBUG
        // `-debugCollectionPeek 1` — через 2 с лайк сид-альбома тем же путём, что тап по
        // сердцу экрана: тайл «Моего» сменяется обложкой. Если альбом уже в избранном, лайк
        // сперва снимается. `<вид>` — первая запись этого вида, `all` — все формы обложки
        // по очереди: альбом, исполнитель, фильм, книга.
        .task {
            guard let mode = UserDefaults.standard.string(forKey: "debugCollectionPeek"), chromeLayer == nil
            else { return }
            let kinds: [CollectionItem.Kind] = mode == "all"
                ? [.album, .artist, .movie, .book]
                : [CollectionItem.Kind(rawValue: mode) ?? .album]
            let store = CollectionStore.shared
            try? await Task.sleep(for: .seconds(2))
            for kind in kinds {
                guard !Task.isCancelled else { return }
                if let item = store.items.first(where: { $0.kind == kind && $0.artwork != nil }) {
                    if store.isFavorite(item.id) { store.setFavorite(item, false) }
                    store.setFavorite(item, true)
                }
                // Показ 2 с и возврат сердца — до следующего вида.
                try? await Task.sleep(for: .seconds(3.5))
            }
        }
        // `-debugRetapTab <сек>` — через столько секунд тап по уже активному табу:
        // поп до корня (или скролл к началу) не проверить без тапа, а шелл не тапает.
        // Только у корневого таббара: его отсчёт идёт от запуска, и слой фильма, открытый
        // к тому времени, он снимает так же, как таббар самого слоя.
        .task {
            let delay = UserDefaults.standard.double(forKey: "debugRetapTab")
            guard delay > 0, chromeLayer == nil else { return }
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            select(navigation.activeTab)
        }
        // `-debugLayerTab <таб>` — через 2 с после появления таббара экрана в слое фильма
        // (режиссёр из «Съёмочной группы») тап по этому табу тем же `select`, что настоящий:
        // смену таба из слоя иначе не проверить. Один раз за процесс.
        .task {
            guard let key = UserDefaults.standard.string(forKey: "debugLayerTab"),
                  let tab = AppTab(debugKey: key), chromeLayer != nil, !Self.didDebugLayerTab else { return }
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, !Self.didDebugLayerTab, navigation.isTop(layer: chromeLayer) else { return }
            Self.didDebugLayerTab = true
            Self.debugLayerTabOrigin = navigation.activeTab
            select(tab)
        }
        // `-debugLayerTabBack 1` — в паре с `-debugLayerTab`: через 2.5 с после ухода из слоя
        // на другой таб корневой таббар возвращает на таб слоя — слой с его стопкой должен
        // встать на место (у каждого таба свой стек, 2026-10-31).
        .task {
            guard UserDefaults.standard.bool(forKey: "debugLayerTabBack"), chromeLayer == nil else { return }
            while Self.debugLayerTabOrigin == nil {
                try? await Task.sleep(for: .milliseconds(300))
                guard !Task.isCancelled else { return }
            }
            try? await Task.sleep(for: .seconds(2.5))
            guard !Task.isCancelled, let origin = Self.debugLayerTabOrigin else { return }
            Self.debugLayerTabOrigin = nil
            select(origin)
        }
        #endif
    }

    #if DEBUG
    private static var didDebugLayerTab = false
    /// Таб, из слоя которого ушли по `-debugLayerTab`, — для `-debugLayerTabBack`.
    private static var debugLayerTabOrigin: AppTab?
    #endif

    /// ВРЕМЕННОЕ: шелл симулятор не тапает, поэтому тап воспроизводится синтетически —
    /// нажатие держится 110ms, отпускание и `select` уходят одним апдейтом, как у `Button`
    /// в `onEnded`. Пара «scaleEffect + animation(value:)» выше повторяет просадку
    /// `PressScaleButtonStyle` (те же кривые `PressMotion`), но снаружи кнопки — это заведомо
    /// более жёсткий случай: анимация не ограничена масштабом.
    private func debugTapCycle() async {
        guard UserDefaults.standard.bool(forKey: "debugTapCycle"), chromeLayer == nil else { return }
        // Два круга и стоп: цикл существует для записи анимаций, а не вечной жизни.
        // Бесконечный отбирал таббар у пользователя до перезапуска приложения —
        // дебаг-флоу обязан заканчиваться сам (жалоба 2026-08-25).
        for _ in 0..<(AppTab.allCases.count * 2) {
            guard !Task.isCancelled else { return }
            try? await Task.sleep(for: .milliseconds(1400))
            let next = AppTab(rawValue: (navigation.activeTab.rawValue + 1) % AppTab.allCases.count) ?? .plus
            debugPressed = next
            try? await Task.sleep(for: .milliseconds(110))
            debugPressed = nil
            select(next)
        }
    }

    private func select(_ tab: AppTab) {
        TabBarMotion.tapHaptic()
        // Тап по своему табу — домой, к его контенту: стек уходит на корень, и поиск,
        // из которого сюда пришли, на корне не встаёт (правка пользователя 2026-10-03).
        // Прежде поп до корня читался возвратом из карточки, и вместо витрины вставала
        // выдача. Отметка ухода гаснет **до** попа: возврат её уже не найдёт.
        // Так же, как при уходе на другой таб (`AppRootView`, onChange таба).
        // Сброс — мгновенный: карточку стек снимает срезом, и гаснущий 0.3 с поиск
        // лёг бы поверх контента таба (второе ревью 2026-10-03). Только когда есть что
        // снимать: на корне тап — уезд к началу экрана, и ему анимация нужна.
        //
        // Из слоя фильма (таббар его экранов, 2026-10-04) свой таб — так же мгновенно:
        // слой снимается срезом, а не сворачивается зумом.
        if tab == navigation.activeTab && (navigation.coveredRoute != nil || navigation.stackDepth > 0) {
            var instant = Transaction()
            instant.disablesAnimations = true
            withTransaction(instant) {
                search.dropSuspension()
                search.isBrowsing = false
                search.collapse()
                navigation.select(tab)
            }
            return
        }
        // Другой таб — со своим стеком, слоем и поиском (решение пользователя 2026-10-31):
        // поиск этого таба не закрывается, а паркуется и вернётся вместе с табом
        // (`AppNavigationState.onTabChange`); слой — мгновенно, это решает сама навигация.
        navigation.select(tab)
    }
}

/// Кнопка таба: тайл 40×40 r14 + лейбл 11/14, зазор 2, кадр 60×62 (figma-tabbar §2);
/// без подписей (дебаг-меню) — один тайл 48×48 по центру того же кадра.
/// Оба состояния всегда в дереве — активация меняет только прозрачности и смещение.
private struct TabBarItem: View {
    let tab: AppTab
    let isActive: Bool
    /// Дебаг-переключатель: активный глиф белый, свечения нет (`TabStyleDebug`).
    @AppStorage(TabStyleDebug.whiteActiveKey) private var whiteActive = false
    /// Дебаг-переключатель: табы без подписей, тайл крупнее (`TabStyleDebug`).
    @AppStorage(TabStyleDebug.labelsHiddenKey) private var labelsHidden = TabStyleDebug.labelsHiddenDefault

    /// Во сколько раз тайл со всем содержимым крупнее макетного 40×40.
    private var tileScale: CGFloat {
        TabStyleDebug.tileScale(labelsHidden: labelsHidden)
    }

    var body: some View {
        VStack(spacing: PlusMetrics.tabIconLabelGap) {
            TabPeekSwap(tab: tab, side: PlusMetrics.tabIconTile * tileScale) { tile }
            if !labelsHidden {
                Text(tab.title)
                    .plusText(.textXS, .medium)
                    .foregroundStyle(isActive ? Color.fillOne : Color.fillSix)
            }
        }
        .frame(width: PlusMetrics.tabItemWidth, height: PlusMetrics.tabItemHeight)
        // Свечение — фоном, чтобы его 155pt не раздували кнопку до своей высоты.
        // Заодно оно попадает под scale пресс-стейта вместе с тайлом и лейблом.
        .background { pulse }
        // Кроссфейд живёт на кнопке, а не на ряде: снаружи на кнопке висит
        // `.animation(value: debugPressed)` синтетического тапа, и на отпускании она
        // перебивала бы транзакцию нажатого таба — он загорался бы кривой нажатия, пока
        // предыдущий гаснет 0,26s. Анимация самого `PressScaleButtonStyle` — только у масштаба.
        .animation(TabBarMotion.activation, value: isActive)
    }

    private var tile: some View {
        let side = PlusMetrics.tabIconTile * tileScale
        let radius = PlusRadius.iconTile * tileScale
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let origin = tab.glyphFrame.origin
        // Один вектор на оба состояния: форма общая, меняется только заливка.
        // Позиция абсолютная — глифы в макете не центрированы и подрезаются краем тайла.
        return ZStack(alignment: .topLeading) {
            Color.clear
            TabGlyph(tab: tab, isActive: false, whiteActive: whiteActive, scale: tileScale)
                .opacity(isActive ? 0 : 1)
                .overlay {
                    TabGlyph(tab: tab, isActive: true, whiteActive: whiteActive, scale: tileScale)
                        .opacity(isActive ? 1 : 0)
                }
                .offset(x: origin.x * tileScale, y: origin.y * tileScale)
        }
        .frame(width: side, height: side)
        .clipShape(shape)
        .glassIconTile(
            cornerRadius: radius,
            border: .white.opacity(
                isActive ? TabBarGeometry.tileBorderOpacity.active : TabBarGeometry.tileBorderOpacity.inactive
            ),
            borderWidth: isActive ? TabBarGeometry.tileBorderWidth.active : TabBarGeometry.tileBorderWidth.inactive
        )
    }

    /// Спарк — экспорт из макета (`tab_spark.png`), а не рисование кодом: лучистую
    /// вспышку из макета `2004:9386` эллипсом с блюром не собрать. Кадр 80×67
    /// растягивает пиксели ассета (99×84 натуральных) — как image-fill в макете;
    /// расхождение пропорций 1.3 % на глаз не существует.
    private var pulse: some View {
        Image("tabSpark")
            .resizable()
            .frame(
                width: TabBarGeometry.sparkSize.width * tileScale,
                height: TabBarGeometry.sparkSize.height * tileScale
            )
            .offset(y: TabBarGeometry.sparkOffset(labelsHidden: labelsHidden) + (isActive ? 0 : TabBarGeometry.sparkRise))
            // Белый активный таб (дебаг): свечение остаётся в дереве, но не видно.
            .opacity(isActive && !whiteActive ? 1 : 0)
            // Своя кривая поверх общей у кнопки: внутренняя анимация перебивает внешнюю
            // для своего поддерева.
            .animation(isActive ? TabBarMotion.glowAppear : TabBarMotion.activation, value: isActive)
            .allowsHitTesting(false)
    }
}

/// Глиф таба в одном из двух видов — общий у плитки и ряда с линзой (`LiquidTabBar`).
/// `scale` — к размеру глифа в тайле 40×40.
struct TabGlyph: View {
    let tab: AppTab
    let isActive: Bool
    /// Активный глиф белый, без градиента (`TabStyleDebug.whiteActiveKey`).
    let whiteActive: Bool
    let scale: CGFloat

    var body: some View {
        let size = tab.glyphFrame.size
        Image(tab.glyphAsset)
            .renderingMode(.template)
            .resizable()
            .frame(width: size.width * scale, height: size.height * scale)
            .foregroundStyle(fill)
            .opacity(isActive ? 1 : TabBarGeometry.inactiveGlyphOpacity)
    }

    private var fill: AnyShapeStyle {
        guard isActive else { return shaded(PlusGradient.inactiveTabGlyph) }
        return whiteActive ? shaded(Color.fillOne) : shaded(PlusGradient.activeTabGlyph)
    }

    /// Заливка с белыми внутренними тенями макета (`TabBarGeometry.glyphInnerShadows`),
    /// смещение и радиус — в масштабе глифа. Глиф остаётся векторным template.
    private func shaded<Base: ShapeStyle>(_ base: Base) -> AnyShapeStyle {
        let scale = tab.glyphScale * scale
        let shadows = TabBarGeometry.glyphInnerShadows
        return AnyShapeStyle(
            base
                .shadow(.inner(
                    color: .white.opacity(shadows[0].opacity),
                    radius: shadows[0].radius * scale, x: 0, y: shadows[0].y * scale
                ))
                .shadow(.inner(
                    color: .white.opacity(shadows[1].opacity),
                    radius: shadows[1].radius * scale, x: 0, y: shadows[1].y * scale
                ))
        )
    }
}

/// Иконка таба, а на «Моём» после добавления — обложка вместо неё: иконка (у плитки —
/// со стеклом) уходит целиком, затем на её месте вырастает обложка, через 2 с — обратно.
struct TabPeekSwap<Icon: View>: View {
    let tab: AppTab
    /// Сторона иконки, от неё считается обложка.
    let side: CGFloat
    @ViewBuilder let icon: Icon
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // Только у «Моего»: остальные табы пик не читают, и их иконка — без лишней обёртки.
        // Масштаб, даже единичный, снимает с содержимого привязку к пикселям: «Книги» с их
        // y = 7.5 вставали на полпикселя ниже, с мыльными кромками.
        if tab == .collection {
            swap
        } else {
            icon
        }
    }

    private var swap: some View {
        let item = CollectionTabPeek.shared.item
        let isPeeking = item != nil
        // Reduce Motion — только прозрачность: обложка сразу под своим наклоном.
        let hiddenScale: CGFloat = reduceMotion ? 1 : TabBarMotion.peekHiddenScale
        return icon
            .opacity(isPeeking ? 0 : 1)
            .scaleEffect(isPeeking ? hiddenScale : 1)
            .animation(isPeeking ? TabBarMotion.peekHiding : TabBarMotion.peekShowing, value: isPeeking)
            .overlay {
                ZStack {
                    if let item {
                        CollectionPeekCover(item: item, side: side * TabBarGeometry.peekCoverShare)
                            .rotationEffect(TabBarMotion.peekCoverTilt)
                            .transition(coverTransition)
                            // После `.transition`: новая сущность на той же обложке — тоже
                            // по очереди, прежняя уходит, затем вырастает следующая.
                            .id(item.id)
                    }
                }
                // Кривые — у самого перехода, здесь только повод его запустить.
                .animation(TabBarMotion.peekHiding, value: item?.id)
            }
    }

    private var coverTransition: AnyTransition {
        // Поза показа — нейтральная, а сам наклон стоит на обложке: у асимметричного перехода
        // в покое действуют обе половины, и наклон в позе удвоился бы.
        let shown = PeekCoverPose(scale: 1, tilt: .zero)
        let hidden = reduceMotion ? shown : PeekCoverPose(
            scale: TabBarMotion.peekHiddenScale, tilt: -TabBarMotion.peekCoverTilt
        )
        let pose = AnyTransition.modifier(active: hidden, identity: shown)
        return .asymmetric(
            insertion: .opacity.animation(TabBarMotion.peekCoverAppearing)
                .combined(with: pose.animation(TabBarMotion.peekCoverGrowing)),
            removal: .opacity.combined(with: pose).animation(TabBarMotion.peekHiding)
        )
    }
}

/// Размер и наклон обложки на «Моём» — одним движением.
private struct PeekCoverPose: ViewModifier {
    let scale: CGFloat
    let tilt: Angle

    func body(content: Content) -> some View {
        content.rotationEffect(tilt).scaleEffect(scale)
    }
}

/// Обложка добавленного на месте тайла «Моё»: форма по виду сущности, габарит — от тайла
/// (константы и ноды — в `TabBarGeometry`).
private struct CollectionPeekCover: View {
    let item: CollectionItem
    /// Сторона квадратной обложки и высота постера.
    let side: CGFloat

    var body: some View { artwork }

    @ViewBuilder
    private var artwork: some View {
        let square = CGSize(width: side, height: side)
        let poster = CGSize(width: side * TabBarGeometry.peekPosterAspect, height: side)
        let posterRadius = side * TabBarGeometry.peekPosterRadius
        switch item.kind {
        case .artist:
            cover(Circle(), size: square)
        case .movie:
            cover(RoundedRectangle(cornerRadius: posterRadius, style: .continuous), size: poster)
        case .book:
            // Карточка книги (`card / book`) в пропорциях `Collection-book`.
            BookFigure(
                geometry: BookFigureGeometry(coverHeight: poster.height).cornerRadius(posterRadius),
                coverWidth: poster.width
            ) {
                if let artwork = item.artwork {
                    // Как у всех книг — `SkeletonArtwork` (см. CLAUDE.md, «Грабли»: `ArtworkImage(...).scaledToFill()` растягивал обложку вширь).
                    SkeletonArtwork(source: artwork)
                }
            }
        case .album, .track, .playlist:
            cover(
                RoundedRectangle(cornerRadius: side * TabBarGeometry.peekSquareRadius, style: .continuous),
                size: square
            )
        }
    }

    /// Распорка задаёт кадр, картинка — `scaledToFill` в оверлее, обводка — внутрь.
    private func cover<S: InsettableShape>(_ shape: S, size: CGSize) -> some View {
        Color.clear
            .frame(width: size.width, height: size.height)
            .overlay {
                if let artwork = item.artwork {
                    ArtworkImage(source: artwork).scaledToFill()
                }
            }
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(
                    .white.opacity(TabBarGeometry.peekBorderOpacity),
                    lineWidth: TabBarGeometry.peekBorderWidth
                )
            }
    }
}
