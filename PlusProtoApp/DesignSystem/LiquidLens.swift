import UIKit

/// Системная линза Liquid Glass — та, что ездит под пальцем в родном таббаре и сегмент-контроле
/// iOS 26 (`_UILiquidLensView`). В покое — ровная серая плашка с нашим бордером, без бликов, поднятая —
/// стекло: преломляет то, что под ним, с радужной кромкой. Переход между видами, свечение
/// и растяжение на ходу рисует система.
///
/// Публичного доступа к ней нет: `glassEffect` / `UIGlassEffect` дают стекло без покоя
/// и без подмены содержимого внутри. Поэтому класс берётся по имени, как `CAFilter` в
/// `BackdropBlurView`; каждый вызов проверен. Нет класса или главного метода (другая iOS) —
/// `isAvailable` ложно, и таббар остаётся на плитках.
@MainActor
final class LiquidLens {
    let view: UIView
    /// Вырез в обычном ряду под линзой — иначе серая иконка просвечивала бы сквозь стекло
    /// рядом с преломлённой. Кладётся прямо над рядом. Свой, а не `overridePunchoutView`
    /// линзы: тот ездит за ней `CAMatchMoveAnimation`, которая в симуляторе не работает, —
    /// вырез стоял в углу и стирал «+» «Главной».
    let punchout: UIView = {
        let view = UIView()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .black
        view.layer.cornerCurve = .continuous
        view.layer.compositingFilter = "destOut"
        return view
    }()

    /// Бордер покоя, внутрь кадра. У поднятой линзы своя, стеклянная кромка — на это время
    /// он прозрачен (`isBorderShown`). Лежит в самой линзе, чтобы тянуться вместе с ней.
    private let border: UIView = {
        let view = UIView()
        view.isUserInteractionEnabled = false
        view.layer.cornerCurve = .continuous
        view.layer.borderWidth = PlusMetrics.hairline
        return view
    }()

    /// Место, размер и скругление — линзе вместе с вырезом, чтобы в анимации они не разошлись.
    var center: CGPoint = .zero {
        didSet { for part in [view, punchout] { part.center = center } }
    }

    func resize(to size: CGSize, cornerRadius: CGFloat) {
        for part in [view, punchout] { part.bounds.size = size }
        border.frame = view.bounds
        for part in [punchout, border] { part.layer.cornerRadius = cornerRadius }
        round(.corners(radius: .fixed(cornerRadius)))
    }

    var alpha: CGFloat = 1 {
        didSet { for part in [view, punchout] { part.alpha = alpha } }
    }

    /// Родная линза — капсула: капсулой настроены все её слои (покой, стекло, преломление,
    /// кромка, срез содержимого). Скругление ставится каждому такому слою — одному корню мало,
    /// остальные остались бы капсулой. Прямые слои-обёртки не трогаем.
    ///
    /// Форму узнаём по `cornerConfiguration`, а не по одному `layer.cornerRadius`: iOS 26 пишет
    /// в слой набор радиусов, и он читается как «не число», а iOS 27 — обычное число, у ещё
    /// не разложенной капсулы это 0. На iPhone 17 Pro с iOS 27.2.1 линза так оставалась кругом
    /// с квадратным бордером (2026-12-22). Главные части берём ещё и по именам: где они лежат
    /// в иерархии, решает система, под корнем их может и не быть.
    private func round(_ corners: UICornerConfiguration) {
        for part in [view] + Self.shapedParts.compactMap(part(named:)) {
            part.cornerConfiguration = corners
            roundChildren(of: part, corners)
        }
        if let wrapper = part(named: "contentWrapper") { roundChildren(of: wrapper, corners) }
    }

    private func roundChildren(of part: UIView, _ corners: UICornerConfiguration) {
        for child in part.subviews where child !== border {
            if child.cornerConfiguration != Self.unspecifiedCorners || child.layer.cornerRadius != 0 {
                child.cornerConfiguration = corners
            }
            roundChildren(of: child, corners)
        }
    }

    private static let shapedParts = ["restingBackground", "glass", "belowGlassWarpBackdrop"]

    private func part(named key: String) -> UIView? {
        guard view.responds(to: NSSelectorFromString(key)) else { return nil }
        return view.value(forKey: key) as? UIView
    }

    private static let unspecifiedCorners = UIView().cornerConfiguration

    private static let className = "_UILiquidLensView"
    private static let liftSelector = NSSelectorFromString("setLifted:animated:alongsideAnimations:completion:")

    static let isAvailable: Bool = {
        guard let type = NSClassFromString(className) as? UIView.Type else { return false }
        return type.instancesRespond(to: liftSelector)
            && type.instancesRespond(to: NSSelectorFromString("setLiftedContentView:"))
    }()

    /// - Parameters:
    ///   - container: куда линза переезжает на время подъёма — общий родитель рядов
    ///   - lensContent: ряд в активном виде, виден только внутри линзы
    init?(container: UIView, lensContent: UIView) {
        guard Self.isAvailable, let type = NSClassFromString(Self.className) as? NSObject.Type,
              let view = type.init() as? UIView
        else { return nil }
        self.view = view
        view.isUserInteractionEnabled = false
        set(container, "liftedContainerView")
        set(lensContent, "liftedContentView")
        set(1, "liftedContentMode")
        set(1, "style")
        set(true, "warpsContentBelow")
        view.addSubview(border)
    }

    var restingColor: UIColor? {
        didSet { set(restingColor, "restingBackgroundColor") }
    }

    var borderColor: UIColor? {
        didSet { border.layer.borderColor = borderColor?.cgColor }
    }

    var isBorderShown = true {
        didSet { border.alpha = isBorderShown ? 1 : 0 }
    }

    private(set) var isLifted = false

    func setLifted(_ lifted: Bool, animated: Bool) {
        guard lifted != isLifted, let method = view.method(for: Self.liftSelector) else { return }
        isLifted = lifted
        typealias Function = @convention(c) (
            NSObject, Selector, Bool, Bool,
            (@convention(block) () -> Void)?, (@convention(block) (Bool) -> Void)?
        ) -> Void
        unsafeBitCast(method, to: Function.self)(view, Self.liftSelector, lifted, animated, nil, nil)
    }

    #if DEBUG
    /// Слои линзы со скруглениями — для `-debugLiquidDump`: устройство линзы своё у каждой iOS.
    var debugTree: String {
        func describe(_ part: UIView, _ depth: Int) -> String {
            let name = String(describing: type(of: part))
            let layer = part.layer
            let line = String(repeating: "  ", count: depth) + "\(name) \(part.frame.integral)"
                + " layer \(layer.cornerRadius) effective \(part.effectiveRadius(corner: .topLeft))"
                + " clips \(part.clipsToBounds) alpha \(part.alpha) \(part.cornerConfiguration)"
            return ([line] + part.subviews.map { describe($0, depth + 1) }).joined(separator: "\n")
        }
        // Части по именам — с тем, где они лежат: на другой iOS это может быть не линза.
        let parts = (Self.shapedParts + ["contentWrapper"]).map { key -> String in
            guard let part = part(named: key) else { return "\(key): нет" }
            let place = part.isDescendant(of: view) ? "в линзе" : "вне линзы, в \(type(of: part.superview))"
            return "\(key): \(place)\n\(describe(part, 1))"
        }
        return ([describe(view, 0)] + parts).joined(separator: "\n")
    }
    #endif

    private func set(_ value: Any?, _ key: String) {
        let setter = "set" + key.prefix(1).uppercased() + key.dropFirst() + ":"
        guard view.responds(to: NSSelectorFromString(setter)) else { return }
        view.setValue(value, forKey: key)
    }
}
