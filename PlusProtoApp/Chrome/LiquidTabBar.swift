import SwiftUI
import UIKit

/// Геометрия таббара с линзой (`TabStyleDebug.liquidGlassKey`). Места табов — те же, что
/// у плиток: кадр 60×62, поля экрана, space-between.
@MainActor
private enum LiquidTabGeometry {
    /// Линза в форме плитки таба — квадрат с её скруглением, а не капсула родного таббара
    /// (правка пользователя 2026-12-22). Сторона и место — как у плиток: 40 над подписью,
    /// 48 без подписей.
    static func side(labelsHidden: Bool) -> CGFloat {
        PlusMetrics.tabIconTile * TabStyleDebug.tileScale(labelsHidden: labelsHidden)
    }

    /// Поднятая линза чуть крупнее: 48 → 54 и 40 → 45. Рост родного таббара, 10–12 pt,
    /// на квадрате читался скачком (правка пользователя 2026-12-22).
    static let liftScale: CGFloat = 1.125
    /// Скругление — в долях стороны, чтобы форма не менялась с подъёмом.
    static let cornerShare = PlusRadius.iconTile / PlusMetrics.tabIconTile

    /// Центр линзы от верха вью
    static func centerY(labelsHidden: Bool) -> CGFloat {
        let label = labelsHidden ? 0 : PlusMetrics.tabIconLabelGap + PlusTextSize.textXS.lineHeight
        return rowTop + (PlusMetrics.tabItemHeight - label) / 2
    }

    /// Насколько активный глиф дошёл до своего места в плитке: 0 — по центру, как неактивный,
    /// 1 — линза ровно над табом. Начинает на полпути между табами; края без излома.
    static func glyphProgress(of tab: AppTab, lensX: CGFloat) -> CGFloat {
        let reach = (center(of: .music) - center(of: .plus)) / 2
        let t = max(0, 1 - abs(center(of: tab) - lensX) / reach)
        return t * t * (3 - 2 * t)
    }

    /// Иконка в покое чуть меньше активной; до размера в плитке дорастает внутри линзы
    /// (правка пользователя 2026-12-22).
    static let restGlyphScale: CGFloat = 0.92

    static func glyphScale(progress: CGFloat) -> CGFloat {
        restGlyphScale + (1 - restGlyphScale) * progress
    }

    /// Поправка на оптическую массу (правки пользователя 2026-12-22): «Книги» и «Кинопоиск» —
    /// самые крупные пятна ряда, около 700 и 640 pt² заливки в покое против 365–510
    /// у остальных. С поправкой — 600 и 570. Только в ряду с линзой: у плиток
    /// размеры макетные.
    static func opticalScale(of tab: AppTab) -> CGFloat {
        switch tab {
        case .books: 0.92
        case .kinopoisk: 0.95
        default: 1
        }
    }

    /// Точка глифа, которая при этой поправке стоит на месте, — та, которой он прижат к плитке,
    /// иначе от кромки линзы он отошёл бы: у «Книг» левый нижний угол, у «Кинопоиска» —
    /// середина правой стороны.
    private static func opticalAnchor(of tab: AppTab) -> UnitPoint {
        switch tab {
        case .books: .bottomLeading
        case .kinopoisk: .trailing
        default: .center
        }
    }

    /// Место глифа в плитке 40×40 с этой поправкой.
    private static func glyphFrame(of tab: AppTab) -> (size: CGSize, origin: CGPoint) {
        let (size, origin) = tab.glyphFrame
        let scale = opticalScale(of: tab)
        let anchor = opticalAnchor(of: tab)
        return (
            CGSize(width: size.width * scale, height: size.height * scale),
            CGPoint(
                x: origin.x + size.width * (1 - scale) * anchor.x,
                y: origin.y + size.height * (1 - scale) * anchor.y
            )
        )
    }

    static func glyphOrigin(of tab: AppTab) -> CGPoint { glyphFrame(of: tab).origin }

    /// Сдвиг глифа из центра плитки на его место в ней («под обрез» к своему углу).
    static func glyphShift(of tab: AppTab, labelsHidden: Bool) -> CGPoint {
        let tile = TabStyleDebug.tileScale(labelsHidden: labelsHidden)
        let glyph = glyphFrame(of: tab)
        let half = PlusMetrics.tabIconTile / 2
        return CGPoint(
            x: (glyph.origin.x + glyph.size.width / 2 - half) * tile,
            y: (glyph.origin.y + glyph.size.height / 2 - half) * tile
        )
    }

    /// Насколько прижатый глиф отъезжает за кромкой выросшей линзы: у «Плюса» — вправо и вверх,
    /// у «Кинопоиска» — вправо, у «Книг» — влево и вниз; не прижатые стоят.
    static func liftShift(of tab: AppTab, labelsHidden: Bool) -> CGPoint {
        let growth = side(labelsHidden: labelsHidden) * (liftScale - 1) / 2
        let glyph = glyphFrame(of: tab)
        func edge(_ origin: CGFloat, _ length: CGFloat) -> CGFloat {
            if origin < 0.5 { return -growth }
            return origin + length > PlusMetrics.tabIconTile - 0.5 ? growth : 0
        }
        return CGPoint(x: edge(glyph.origin.x, glyph.size.width), y: edge(glyph.origin.y, glyph.size.height))
    }

    /// Высота вью: от низа action bar до низа экрана — вся зона таббара ловит палец.
    static var height: CGFloat { rowTop + PlusMetrics.tabItemHeight + PlusChromeMetrics.chromeBottom }
    /// Верх кадров табов внутри вью
    static var rowTop: CGFloat { PlusChromeMetrics.actionBarToTabsGap + PlusChromeMetrics.tabsRowTopPadding }

    static func center(of tab: AppTab) -> CGFloat {
        let first = PlusMetrics.screenMargin + PlusMetrics.tabItemWidth / 2
        let span = PlusMetrics.screenWidth - 2 * first
        let x = first + span * CGFloat(tab.rawValue) / CGFloat(AppTab.allCases.count - 1)
        // По пикселям: на половине пикселя кромка плитки и глиф под обрез к ней мылились бы.
        let scale = UIScreen.main.scale
        return (x * scale).rounded() / scale
    }

    static func tab(at x: CGFloat) -> AppTab {
        AppTab.allCases.min { abs(center(of: $0) - x) < abs(center(of: $1) - x) } ?? .plus
    }
}

private enum LiquidTabMotion {
    /// Перелёт линзы к табу — пружина почти без отскока: линза сама тянется на ходу.
    static let flight: TimeInterval = 0.38
    static let flightBounce: CGFloat = 0.12
    /// Рост линзы с подъёмом — пружина без отскока: отклик сразу, доезд мягкий.
    static let lift: TimeInterval = 0.45
    /// Обратно — дольше и с мягким началом (ease-in-out): пружина проходила половину пути
    /// в первые кадры, и на отпускании линза схлопывалась (правка пользователя 2026-12-22).
    static let settle: TimeInterval = 0.5
    /// Бордер покоя (задача пользователя 2026-12-22): с подъёмом сразу уступает кромке
    /// стекла, назад проявляется, когда линза уже встала на место и стекло погасло.
    static let borderHide: TimeInterval = 0.2
    static let borderShow: TimeInterval = 0.35
    static let borderShowDelay: TimeInterval = 0.25
    /// Сколько линза остаётся стеклом после отпускания в перелёте: опускается уже на месте.
    static let landing: TimeInterval = 0.18
    /// Короткий тап по своему табу: стекло успевает показаться.
    static let minimumLift: TimeInterval = 0.2
    /// Сдвиг пальца, с которого тап становится перетаскиванием
    static let dragSlop: CGFloat = 6
    /// За крайними табами линза тянется туго и не дальше этого.
    static let edgePull: CGFloat = 10
    /// «Уменьшение движения»: без перелёта и стекла, выделение меняет место прозрачностью.
    static let crossfade: TimeInterval = 0.2
}

/// Таббар с системной линзой (задача пользователя 2026-12-22, по образцу родного таббара
/// iOS 26): иконки без плиток, под активной — серая плитка с тонким бордером, без свечения. Палец
/// поднимает её в стекло, оно едет за ним и преломляет иконки, отпустили — опускается
/// на ближайший таб. Тап — тот же подъём, перелёт и посадка. Смена таба — на отпускании.
struct LiquidTabBar: UIViewRepresentable {
    let activeTab: AppTab
    let labelsHidden: Bool
    /// На «Моём» показана обложка добавленного (`CollectionTabPeek`).
    let isPeeking: Bool
    /// Таббар погашен — открыт поиск. Прозрачность и касания выключаем сами, а не
    /// `.opacity` и `.allowsHitTesting` снаружи: под ними SwiftUI перекладывает UIKit-вью
    /// в промежуточный контейнер, а на возврате из поиска — обратно, и всё это внутри
    /// `UIView.animate` ухода клавиатуры (`KeyboardObserver.dismissSmoothly`). Место в
    /// контейнере и место на экране — разные числа (12 и 790), и таббар летел сверху вниз
    /// через весь экран (правка пользователя 2026-12-22).
    let isHidden: Bool
    let onSelect: (AppTab) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static var height: CGFloat { LiquidTabGeometry.height }

    func makeUIView(context: Context) -> LiquidTabBarUIView {
        LiquidTabBarUIView(activeTab: activeTab)
    }

    func updateUIView(_ view: LiquidTabBarUIView, context: Context) {
        view.onSelect = onSelect
        view.reduceMotion = reduceMotion
        view.update(activeTab: activeTab, labelsHidden: labelsHidden, isPeeking: isPeeking)
        view.isUserInteractionEnabled = !isHidden
        let alpha: CGFloat = isHidden ? 0 : 1
        // Кривой, что пришла с транзакцией, — той же, что едет бар.
        if view.alpha != alpha { context.animate { view.alpha = alpha } }
    }
}

final class LiquidTabBarUIView: UIView {
    var onSelect: (AppTab) -> Void = { _ in }
    var reduceMotion = false

    private let content: UIHostingController<LiquidTabRow>
    /// Активные иконки, видны только внутри линзы.
    private let lensContent = UIView()
    private let glyphs = AppTab.allCases.map(LiquidActiveGlyph.init)
    /// Подписи — над линзой: стоят под плиткой, а поднятое стекло доставало до их верха
    /// и размазывало буквы радугой по нижней кромке.
    private let labels: UIHostingController<LiquidTabRow>
    /// Обёртка активного ряда: линза кладёт рядом с ним собственный вырез, который
    /// в симуляторе стоит на месте (`LiquidLens.punchout`), — здесь ему нечего вырезать.
    private let lensContentLayer = UIView()
    private var lens: LiquidLens?

    private var activeTab: AppTab
    private var labelsHidden: Bool?
    private var isPeeking = false
    /// Где линза должна стоять — с поправкой на палец; анимация ведёт к этой точке.
    private var lensX: CGFloat

    private struct Grab {
        let startX: CGFloat
        let baseX: CGFloat
        let tab: AppTab
        let start: TimeInterval
        var isDragging = false
    }

    private var grab: Grab?
    private var liftedAt: TimeInterval = 0
    private var landing: DispatchWorkItem?

    init(activeTab: AppTab) {
        self.activeTab = activeTab
        lensX = LiquidTabGeometry.center(of: activeTab)
        content = .overlay(LiquidTabRow(part: .icons))
        labels = .overlay(LiquidTabRow(part: .labels(lit: activeTab)))
        super.init(frame: .zero)
        lensContentLayer.isUserInteractionEnabled = false
        lensContentLayer.addSubview(lensContent)
        for glyph in glyphs { lensContent.addSubview(glyph.slot) }
        lens = LiquidLens(container: self, lensContent: lensContent)
        lens?.restingColor = UIColor(Color.buttonsPrimary)
        lens?.borderColor = UIColor(Color.fillNine)
        for layer in [content.view, lens?.punchout, lensContentLayer, lens?.view, labels.view] {
            if let layer { addSubview(layer) }
        }
        // Поднимаясь, линза сама переставляет себя наверх.
        labels.view.layer.zPosition = 1
        let press = UILongPressGestureRecognizer(target: self, action: #selector(handlePress))
        press.minimumPressDuration = 0
        press.allowableMovement = .greatestFiniteMagnitude
        addGestureRecognizer(press)
        startDebugDrag()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) не используется") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let row = CGRect(
            x: 0, y: LiquidTabGeometry.rowTop, width: bounds.width, height: PlusMetrics.tabItemHeight
        )
        content.view.frame = row
        labels.view.frame = row
        lensContentLayer.frame = bounds
        lensContent.frame = bounds
        if grab == nil, landing == nil { placeLens() }
    }

    func update(activeTab tab: AppTab, labelsHidden: Bool, isPeeking: Bool) {
        if labelsHidden != self.labelsHidden {
            self.labelsHidden = labelsHidden
            for glyph in glyphs { glyph.layout(labelsHidden: labelsHidden) }
            resizeLens()
            placeLens()
        }
        if isPeeking != self.isPeeking {
            self.isPeeking = isPeeking
            // В такт обложке (`TabPeekSwap`): плитка уходит вместе с сердцем, до неё,
            // и возвращается с ним же, после.
            UIView.animate(
                withDuration: isPeeking ? TabBarMotion.peekHide : TabBarMotion.peekShow,
                delay: isPeeking ? 0 : TabBarMotion.peekHandoff,
                options: [isPeeking ? .curveEaseInOut : .curveEaseOut, .beginFromCurrentState, .allowUserInteraction]
            ) {
                self.resizeLens()
                self.updateLensVisibility()
                self.placeLens()
            }
        }
        guard tab != activeTab else { return }
        activeTab = tab
        // Палец на линзе — таб сменили не им (тост «Моё»): линза доедет, когда отпустят.
        guard grab == nil else { return }
        fly(to: tab)
    }

    private func resizeLens() {
        guard let lens, let labelsHidden else { return }
        let scale: CGFloat = if isLensHidden {
            reduceMotion ? 1 : TabBarMotion.peekHiddenScale
        } else {
            lens.isLifted ? LiquidTabGeometry.liftScale : 1
        }
        let side = LiquidTabGeometry.side(labelsHidden: labelsHidden) * scale
        followLensEdge()
        lens.resize(
            to: CGSize(width: side, height: side), cornerRadius: side * LiquidTabGeometry.cornerShare
        )
    }

    /// Линза и иконки под ней: подъезжая к табу, видим внутри стекла, как его иконка уходит
    /// под обрез к своему углу и чуть подрастает. В перелёте всё это ведёт одна пружина.
    private func placeLens() {
        guard let labelsHidden else { return }
        lens?.center = CGPoint(x: lensX, y: LiquidTabGeometry.centerY(labelsHidden: labelsHidden))
        for glyph in glyphs {
            // Глиф свёрстан сразу на своём месте и в полный размер — в стороне от линзы
            // отодвигаем его к центру и уменьшаем до размера покоя.
            let progress = LiquidTabGeometry.glyphProgress(of: glyph.tab, lensX: lensX)
            let shift = LiquidTabGeometry.glyphShift(of: glyph.tab, labelsHidden: labelsHidden)
            // Обложка добавленного на «Моём» — своего размера и под линзой, её не уменьшаем.
            let isCover = isPeeking && glyph.tab == .collection
            let scale = isCover ? 1 : LiquidTabGeometry.glyphScale(progress: progress)
            // Масштаб — от центра вью, а глиф в стороне от него: сдвиг это учитывает.
            glyph.view.transform = CGAffineTransform(
                a: scale, b: 0, c: 0, d: scale,
                tx: shift.x * (progress - scale), ty: shift.y * (progress - scale)
            )
        }
        followLensEdge()
    }

    /// Поднятая линза шире плитки — прижатые к кромке иконки едут за ней, не меняя размера.
    /// На месте плитки, а не на самом глифе: подъём и перелёт идут разными кривыми.
    private func followLensEdge() {
        guard let lens, let labelsHidden else { return }
        for glyph in glyphs {
            let shift = LiquidTabGeometry.liftShift(of: glyph.tab, labelsHidden: labelsHidden)
            let share = lens.isLifted ? LiquidTabGeometry.glyphProgress(of: glyph.tab, lensX: lensX) : 0
            glyph.slot.transform = CGAffineTransform(translationX: shift.x * share, y: shift.y * share)
        }
    }

    /// На активном «Моём» обложка добавленного встаёт вместо плитки, а не поверх неё, —
    /// как в ряду с плитками. Стекло в полёте остаётся и гаснет уже на посадке.
    private var isLensHidden: Bool {
        isPeeking && activeTab == .collection && lens?.isLifted == false
    }

    private func updateLensVisibility() {
        lens?.alpha = isLensHidden ? 0 : 1
    }

    /// Белая подпись — у таба под линзой.
    private func light(_ tab: AppTab) {
        guard labels.rootView.part != .labels(lit: tab) else { return }
        labels.rootView.part = .labels(lit: tab)
    }

    // MARK: Палец

    @objc private func handlePress(_ press: UILongPressGestureRecognizer) {
        let x = press.location(in: self).x
        switch press.state {
        case .began: begin(at: x)
        case .changed: move(to: x)
        case .ended: end()
        case .cancelled, .failed: cancel()
        default: break
        }
    }

    private func begin(at x: CGFloat) {
        let tab = LiquidTabGeometry.tab(at: x)
        let base = LiquidTabGeometry.center(of: tab)
        grab = Grab(startX: x, baseX: base, tab: tab, start: CACurrentMediaTime())
        lift()
        light(tab)
        // Линза подъезжает под палец с касанием, а не с отпусканием.
        if !reduceMotion, base != lensX { travel(to: base) }
    }

    private func move(to x: CGFloat) {
        guard var grab, !reduceMotion else { return }
        let shift = x - grab.startX
        if !grab.isDragging {
            guard abs(shift) > LiquidTabMotion.dragSlop else { return }
            grab.isDragging = true
            self.grab = grab
        }
        lensX = Self.resisted(grab.baseX + shift)
        light(LiquidTabGeometry.tab(at: lensX))
        // Пока линза ещё подлетает под палец — ведём её пружиной, дальше — ровно за ним.
        if CACurrentMediaTime() - grab.start < LiquidTabMotion.flight {
            travel(to: lensX)
        } else {
            placeLens()
        }
    }

    private func end() {
        guard let grab else { return }
        self.grab = nil
        let tab = grab.isDragging ? LiquidTabGeometry.tab(at: lensX) : grab.tab
        // Унесли и вернули на свой таб — передумали: не тап «к корню».
        let isReturn = grab.isDragging && tab == activeTab
        fly(to: tab)
        guard !isReturn else { return }
        activeTab = tab
        // Со следующего прохода: смена таба собирает целый экран, и перелёт, отданный
        // системе в том же проходе, ждал бы её.
        DispatchQueue.main.async { [onSelect] in onSelect(tab) }
    }

    private func cancel() {
        grab = nil
        fly(to: activeTab)
    }

    /// За крайними табами линза отстаёт от пальца и упирается в мягкий потолок.
    private static func resisted(_ x: CGFloat) -> CGFloat {
        let first = LiquidTabGeometry.center(of: AppTab.allCases.first ?? .plus)
        let last = LiquidTabGeometry.center(of: AppTab.allCases.last ?? .collection)
        let edge = min(max(x, first), last)
        let over = x - edge
        guard over != 0 else { return x }
        let pull = LiquidTabMotion.edgePull
        return edge + (over > 0 ? 1 : -1) * pull * (1 - 1 / (abs(over) / (pull * 4) + 1))
    }

    // MARK: Линза

    private func lift() {
        landing?.cancel()
        landing = nil
        guard !reduceMotion, let lens else { return }
        guard !lens.isLifted else { return }
        liftedAt = CACurrentMediaTime()
        setLifted(true)
    }

    /// Стекло и размер — вместе: линза подрастает, поднимаясь.
    private func setLifted(_ lifted: Bool) {
        lens?.setLifted(lifted, animated: true)
        let changes = {
            self.resizeLens()
            self.updateLensVisibility()
        }
        if lifted {
            UIView.animate(
                springDuration: LiquidTabMotion.lift, bounce: 0,
                options: [.beginFromCurrentState, .allowUserInteraction], animations: changes
            )
        } else {
            UIView.animate(
                withDuration: LiquidTabMotion.settle, delay: 0,
                options: [.curveEaseInOut, .beginFromCurrentState, .allowUserInteraction], animations: changes
            )
        }
        UIView.animate(
            withDuration: lifted ? LiquidTabMotion.borderHide : LiquidTabMotion.borderShow,
            delay: lifted ? 0 : LiquidTabMotion.borderShowDelay,
            options: [.curveEaseInOut, .beginFromCurrentState, .allowUserInteraction]
        ) { self.lens?.isBorderShown = !lifted }
    }

    /// Подъём, перелёт и посадка. Палец уже поднял линзу — остаются перелёт и посадка.
    private func fly(to tab: AppTab) {
        let target = LiquidTabGeometry.center(of: tab)
        light(tab)
        guard !reduceMotion else {
            lensX = target
            UIView.transition(
                with: self, duration: LiquidTabMotion.crossfade,
                options: [.transitionCrossDissolve, .allowUserInteraction]
            ) {
                self.placeLens()
                self.updateLensVisibility()
            }
            return
        }
        lift()
        let isMoving = (lens?.view.layer.presentation()?.position.x ?? lensX).distance(to: target).magnitude > 1
        travel(to: target)
        let now = CACurrentMediaTime()
        let delay = max(isMoving ? LiquidTabMotion.landing : 0, liftedAt + LiquidTabMotion.minimumLift - now)
        let landing = DispatchWorkItem { [weak self] in
            self?.landing = nil
            self?.setLifted(false)
        }
        self.landing = landing
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: landing)
    }

    private func travel(to x: CGFloat) {
        lensX = x
        UIView.animate(
            springDuration: LiquidTabMotion.flight, bounce: LiquidTabMotion.flightBounce,
            options: [.beginFromCurrentState, .allowUserInteraction]
        ) { placeLens() }
    }

    // MARK: Отладка

    /// `-debugLiquidDump 1` — в консоль дерево слоёв линзы в покое и поднятой.
    private func debugDump(_ title: String) {
        #if DEBUG
        guard UserDefaults.standard.bool(forKey: "debugLiquidDump"), let lens else { return }
        print("LIQUID \(title) iOS \(UIDevice.current.systemVersion)\n\(lens.debugTree)\nLIQUID END")
        #endif
    }

    /// `-debugLiquidDrag 1` — через 2 с палец «берёт» активный таб, медленно ведёт линзу до
    /// последнего, держит секунду и отпускает: перетаскивание из шелла не воспроизвести.
    private func startDebugDrag() {
        #if DEBUG
        guard UserDefaults.standard.bool(forKey: "debugLiquidDrag") else { return }
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard let self, window != nil else { return }
            debugDump("покой до подъёма")
            let from = LiquidTabGeometry.center(of: activeTab)
            let to = LiquidTabGeometry.center(of: .collection)
            begin(at: from)
            let start = CACurrentMediaTime()
            let duration = 2.4
            while CACurrentMediaTime() - start < duration {
                let t = (CACurrentMediaTime() - start) / duration
                move(to: from + (to - from) * t)
                try? await Task.sleep(for: .milliseconds(8))
            }
            try? await Task.sleep(for: .seconds(1))
            debugDump("поднята")
            end()
            try? await Task.sleep(for: .seconds(2))
            debugDump("покой после посадки")
        }
        #endif
    }
}

private extension UIHostingController {
    /// Прозрачный слой таббара: ни безопасных зон, ни касаний.
    static func overlay(_ content: Content) -> UIHostingController<Content> {
        let host = UIHostingController(rootView: content)
        host.safeAreaRegions = []
        host.view.backgroundColor = .clear
        host.view.isUserInteractionEnabled = false
        return host
    }
}

/// Активная иконка таба (задача пользователя 2026-12-22): на своём месте в плитке — «Плюс»,
/// «Кинопоиск» и «Книги» под обрез к углу, срезает их линза. Пока линза в стороне, иконка
/// по центру и чуть меньше, как неактивная. Место и размер — трансформом, а не раскладкой:
/// на перетаскивании они меняются каждый кадр.
@MainActor
private final class LiquidActiveGlyph {
    let tab: AppTab
    /// Место плитки в ряду; едет за кромкой поднятой линзы.
    let slot = UIView()
    private let host: UIHostingController<LiquidTileGlyph>
    var view: UIView { host.view }

    init(tab: AppTab) {
        self.tab = tab
        host = .overlay(LiquidTileGlyph(tab: tab))
        slot.addSubview(host.view)
    }

    func layout(labelsHidden: Bool) {
        let side = LiquidTabGeometry.side(labelsHidden: labelsHidden)
        slot.bounds.size = CGSize(width: side, height: side)
        slot.center = CGPoint(
            x: LiquidTabGeometry.center(of: tab), y: LiquidTabGeometry.centerY(labelsHidden: labelsHidden)
        )
        view.bounds.size = slot.bounds.size
        view.center = CGPoint(x: side / 2, y: side / 2)
    }
}

/// Активный глиф на месте, которое ему отводит плитка (`LiquidTabGeometry.glyphFrame`).
/// Заливка белая, без фиолетового градиента плиток (правка пользователя 2026-12-22).
private struct LiquidTileGlyph: View {
    let tab: AppTab
    @AppStorage(TabStyleDebug.labelsHiddenKey) private var labelsHidden = TabStyleDebug.labelsHiddenDefault

    var body: some View {
        let scale = TabStyleDebug.tileScale(labelsHidden: labelsHidden)
        let side = LiquidTabGeometry.side(labelsHidden: labelsHidden)
        let origin = LiquidTabGeometry.glyphOrigin(of: tab)
        TabPeekSwap(tab: tab, side: side) {
            TabGlyph(
                tab: tab, isActive: true, whiteActive: true,
                scale: scale * LiquidTabGeometry.opticalScale(of: tab)
            )
                .offset(x: origin.x * scale, y: origin.y * scale)
                .frame(width: side, height: side, alignment: .topLeading)
        }
    }
}

/// Ряд неактивных иконок или ряд подписей — раскладка у них одна. Активные иконки лежат
/// отдельно (`LiquidActiveGlyph`) и видны только внутри линзы, поэтому иконка загорается
/// ровно там, где над ней стекло.
private struct LiquidTabRow: View {
    enum Part: Equatable {
        case icons
        case labels(lit: AppTab)
    }

    var part: Part
    @AppStorage(TabStyleDebug.labelsHiddenKey) private var labelsHidden = TabStyleDebug.labelsHiddenDefault

    var body: some View {
        HStack(spacing: 0) {
            ForEach(AppTab.allCases) { tab in
                item(tab)
                if tab != AppTab.allCases.last {
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(.horizontal, PlusMetrics.screenMargin)
    }

    private func item(_ tab: AppTab) -> some View {
        let side = LiquidTabGeometry.side(labelsHidden: labelsHidden)
        return VStack(spacing: PlusMetrics.tabIconLabelGap) {
            Color.clear
                .frame(width: side, height: side)
                .overlay { icon(tab, side: side) }
            if !labelsHidden {
                Color.clear
                    .frame(height: PlusTextSize.textXS.lineHeight)
                    .overlay { label(tab) }
            }
        }
        .frame(width: PlusMetrics.tabItemWidth, height: PlusMetrics.tabItemHeight)
    }

    @ViewBuilder
    private func icon(_ tab: AppTab, side: CGFloat) -> some View {
        if part == .icons {
            TabPeekSwap(tab: tab, side: side) {
                TabGlyph(
                    tab: tab, isActive: false, whiteActive: false,
                    scale: TabStyleDebug.tileScale(labelsHidden: labelsHidden)
                        * LiquidTabGeometry.restGlyphScale * LiquidTabGeometry.opticalScale(of: tab)
                )
                .frame(width: side, height: side)
            }
        }
    }

    @ViewBuilder
    private func label(_ tab: AppTab) -> some View {
        if case .labels(let lit) = part {
            Text(tab.title)
                .plusText(.textXS, .medium)
                .foregroundStyle(tab == lit ? Color.fillOne : Color.fillSix)
                .animation(TabBarMotion.activation, value: lit)
                .fixedSize()
        }
    }
}
