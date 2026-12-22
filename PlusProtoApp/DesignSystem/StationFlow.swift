import SwiftUI

/// Числа течения станции — в долях стороны картинки и секундах.
enum StationFlowConfig {
    /// Размах изгиба: ~4.4 pt на обложке 109.
    static let amplitude: CGFloat = 0.04
    /// Свет на склонах — втрое слабее волны запуска (`LiftWaveConfig.shade`): он здесь
    /// всё время, а не на секунду.
    static let shade: Float = 0.1
    /// Периоды изгиба, линзы и покачивания, с. Некратны — движение не повторяется на глазах.
    static let periods: (bend: Double, lift: Double, bob: Double) = (4.2, 5.7, 7.3)
    /// Течение набирает силу под волной запуска (`LiftWaveConfig.duration` 1.3) и доходит
    /// до полной, когда та погасла: одна волна переходит в другую без остановки.
    static let fadeIn: Double = 1.6
    /// Пауза: картинка успокаивается, а не замирает на полпути.
    static let fadeOut: Double = 0.9
}

/// Картинка станции плавно плывёт волнами, пока `isActive` (шейдер
/// `Shaders/StationFlow.metal`). Кадр, раскладка и соседи не меняются — двигаются только
/// пиксели внутри `side` + `outset`.
///
/// Время — аналитически, в `@State` на кадре ничего не пишется. `TimelineView` один и
/// постоянный: две ветки, статичная и живая, моргали бы на стыке (как у волны Recently);
/// в покое он на паузе, шейдер выключен, пиксели исходные.
struct StationFlow: ViewModifier {
    let isActive: Bool
    /// Сторона картинки
    let side: CGFloat
    /// Поле под рисунок за кадром картинки
    var outset: CGFloat = 0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var envelope = Envelope()
    @State private var isTicking = false

    private typealias Config = StationFlowConfig

    /// «Уменьшение движения» — течения нет: о запуске говорит вспышка `LiftWave`.
    private var isFlowing: Bool { isActive && !reduceMotion && scenePhase == .active }

    func body(content: Content) -> some View {
        // Движение медленное: 60 кадров неотличимы от 120, а работы вдвое меньше.
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !isTicking)) { timeline in
            flow(
                content,
                time: timeline.date.timeIntervalSince(envelope.epoch),
                strength: isTicking ? envelope.value(at: timeline.date) : 0
            )
        }
        // Чужая анимация (пресс, смена выдачи) не должна подхватить параметры шейдера.
        .transaction { $0.animation = nil }
        .onChange(of: isFlowing, initial: true) { _, flowing in
            guard flowing || isTicking else { return }
            envelope.retarget(flowing ? 1 : 0, over: flowing ? Config.fadeIn : Config.fadeOut, at: .now)
            isTicking = true
        }
        .task(id: isFlowing) {
            guard !isFlowing, isTicking else { return }
            try? await Task.sleep(for: .seconds(Config.fadeOut))
            guard !Task.isCancelled else { return }
            isTicking = false
        }
    }

    private func flow(_ content: Content, time: TimeInterval, strength: Double) -> some View {
        let amplitude = side * Config.amplitude
        let center = side / 2 + outset
        return content
            .padding(outset)
            .layerEffect(
                ShaderLibrary.stationFlow(
                    .float2(CGPoint(x: center, y: center)),
                    .float(Float(side)),
                    .float3(
                        Self.phase(time, Config.periods.bend),
                        Self.phase(time, Config.periods.lift),
                        Self.phase(time, Config.periods.bob)
                    ),
                    .float(Float(strength)),
                    .float(Float(amplitude)),
                    .float(Config.shade)
                ),
                // Три волны вместе — не больше 1.6 и 1.3 размаха по осям.
                maxSampleOffset: CGSize(width: amplitude * 2, height: amplitude * 2),
                isEnabled: strength > 0
            )
            .padding(-outset)
    }

    /// Фаза волны в [0, 2π): считается в `Double`, иначе у `Float` на долгом
    /// воспроизведении не хватит точности и движение пойдёт ступенями.
    private static func phase(_ time: TimeInterval, _ period: Double) -> Float {
        let turns = time / period
        return Float((turns - turns.rounded(.down)) * 2 * .pi)
    }

    /// Сила течения: от текущего значения к новому по ease-in-out. Пауза и повторный
    /// запуск посреди перехода продолжают с того места, где он был.
    private struct Envelope {
        /// Отсчёт фаз. Обновляется только из покоя — на ходу волны не прыгают.
        private(set) var epoch = Date.now
        private var from = 0.0
        private var target = 0.0
        private var start = Date.now
        private var duration = 1.0

        func value(at date: Date) -> Double {
            let t = min(1, max(0, date.timeIntervalSince(start) / duration))
            return from + (target - from) * t * t * (3 - 2 * t)
        }

        mutating func retarget(_ value: Double, over duration: Double, at date: Date) {
            from = self.value(at: date)
            if from == 0 { epoch = date }
            target = value
            start = date
            self.duration = duration
        }
    }
}
