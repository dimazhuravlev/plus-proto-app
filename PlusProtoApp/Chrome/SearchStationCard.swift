import SwiftUI

/// Станция «Моей волны» в сетке выдачи — `vibe card` макета `25566:29543` (задача
/// пользователя 2026-12-22): квадрат на ширину колонки со свечением и иллюстрацией агента,
/// сразу под ним, без зазора, название и «Моя волна» по центру. Станции и иллюстрации —
/// те же, что в микс-карусели «Главной» (`VibePromoStation.all`).
struct SearchStationCard: View {
    let station: VibePromoStation

    var body: some View {
        SearchStationButton(
            station: station,
            coverSize: MosaicLayout.card,
            style: PressScaleButtonStyle(pressedScale: PressMotion.cardScale)
        ) { cover in
            VStack(spacing: 0) {
                cover
                MosaicCardLabel(title: station.name, caption: SearchStationCopy.caption, isCentered: true)
            }
            .contentShape(.rect)
        }
    }
}

/// Та же станция строкой таба «Музыка» (задача пользователя 2026-12-22; макета нет) —
/// общая строка полных списков с обложкой 80. «+» справа нет: станцию коллекция не хранит.
struct SearchStationRow: View {
    let station: VibePromoStation
    let isFirst: Bool

    var body: some View {
        SearchStationButton(
            station: station,
            coverSize: CollectionListLayout.cover,
            coverOrigin: CGPoint(x: CollectionListLayout.side, y: CollectionListLayout.rowPadding),
            // Отклик рисует сама строка, черты стоят.
            style: BareButtonStyle()
        ) { cover in
            CollectionListItem(title: station.name, subtitle: SearchStationCopy.caption, isFirst: isFirst) {
                cover
            } trailing: {
                EmptyView()
            }
        }
    }
}

enum SearchStationCopy {
    static let caption = "Моя волна"
}

// MARK: - Запуск

/// Волна по обложке, пока станция играет.
private enum SearchStationWaveConfig {
    /// Секунды между началами волн: волна идёт `LiftWaveConfig.duration`, остальное — покой
    /// (проба пользователя 2026-12-28: «раз в 3 секунды»).
    static let period: Double = 3
    /// Прозрачность свечения под иллюстрацией на гребне волны; в покое — `glowOpacity`
    /// обложки (0.5). Свечение разгорается и гаснет вместе с каждой волной (задача
    /// пользователя 2026-12-28: «плавно менять яркость через opacity»; при 0.8 «разница
    /// не очень большая» — до единицы, правка пользователя того же дня).
    static let glowPeakOpacity = 1.0
    /// Секунды пульса свечения — дольше самой волны («удлиним время изменения прозрачности,
    /// только у него» — правка пользователя 2026-12-28; число — проба агента): стартует
    /// с волной, пик через секунду, когда кольцо уже ушло за обложку. Не длиннее `period`.
    static let glowDuration: Double = 2
}

/// Пульс свечения: прозрачность — колокол sin² от фазы, как сила волны в шейдере `liftWave`.
/// Целая фаза — покой, середина между целыми — пик. Фаза — номер волны: анимация ведёт её
/// к следующему целому линейно, значение — функция фазы, в `@State` на кадре ничего
/// не пишется. Новая волна посреди пульса (пауза и снова запуск) продолжает с текущего
/// значения, без скачка — `keyframeAnimator` на этом месте начинал бы с нуля.
private struct SearchStationGlowPulse: ViewModifier, Animatable {
    var phase: Double
    let rest: Double
    let peak: Double

    var animatableData: Double {
        get { phase }
        set { phase = newValue }
    }

    func body(content: Content) -> some View {
        let wave = sin(.pi * phase)
        content.opacity(rest + (peak - rest) * wave * wave)
    }
}

/// Кнопка станции — одна на карточку сетки и строку таба. Своего экрана у станции нет:
/// тап включает её волну, выдача остаётся на месте; повторный — пауза и снова запуск,
/// как у станции промо. На запуске по обложке идёт волна от пальца (`LiftWave`) и, пока
/// эта станция играет, повторяется из той же точки (`SearchStationWaveConfig.period`);
/// на паузе обложка неподвижна; подпись стоит всегда.
private struct SearchStationButton<Style: ButtonStyle, Label: View>: View {
    let station: VibePromoStation
    let coverSize: CGFloat
    /// Угол обложки в координатах кнопки
    var coverOrigin: CGPoint = .zero
    let style: Style
    @ViewBuilder let label: (SearchStationCover) -> Label

    @Environment(ActionBarState.self) private var actionBar
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var wave = PromoPetalWave<String>(duration: LiftWaveConfig.duration)
    /// Как у остальных карточек сетки (`MosaicMotion.contentAppear`).
    @State private var isContentShown = false

    private var isWaveEnabled: Bool { HomePresentationSettings.shared.promoLiftWaveEnabled }

    /// Играет именно эта станция, а не любая волна: станцию трек несёт с собой и на
    /// следующий трек очереди.
    private var isStationPlaying: Bool {
        guard actionBar.isMusicPlaying, let music = actionBar.music, MyVibeTracks.isVibe(music.id) else { return false }
        return music.vibeStation?.id == station.id
    }

    /// Волна повторяется, пока станция играет. «Уменьшение движения» — только вспышка
    /// запуска, без повторов; приложение не на экране — шейдер и так выключен.
    private var repeatsWave: Bool {
        isWaveEnabled && isStationPlaying && !reduceMotion && scenePhase == .active
    }

    var body: some View {
        Button(action: play) {
            label(SearchStationCover(station: station, size: coverSize, pulse: wave.pulses[station.id]))
                .opacity(isContentShown ? 1 : 0)
        }
        .buttonStyle(style)
        .simultaneousGesture(
            SpatialTapGesture().onEnded { tap in
                wave.recordTouch(onCover(tap.location), at: station.id, time: ProcessInfo.processInfo.systemUptime)
            },
            including: isWaveEnabled ? .all : .subviews
        )
        .accessibilityHint("Включить станцию")
        .onAppear {
            guard !isContentShown else { return }
            withAnimation(MosaicMotion.contentAppear) { isContentShown = true }
        }
        // Первую волну пускает тап (`play`), следующие — отсюда, раз в период от начала
        // игры: запись в состояние раз в несколько секунд, между волнами ничего не тикает.
        // Точка — та же, что у волны запуска: повтор читается продолжением того же касания;
        // её нет (карточка появилась при уже играющей станции) — центр обложки.
        .task(id: repeatsWave) {
            guard repeatsWave else { return }
            while true {
                try? await Task.sleep(for: .seconds(SearchStationWaveConfig.period))
                guard !Task.isCancelled else { return }
                wave.launch(
                    at: station.id,
                    fallbackOrigin: wave.pulses[station.id]?.origin ?? CGPoint(x: coverSize / 2, y: coverSize / 2),
                    time: ProcessInfo.processInfo.systemUptime
                )
            }
        }
        #if DEBUG
        // `-debugSearchStationTap 1` — тап по станции выдачи: волну из шелла не запустить;
        // `2` — сначала убрать клавиатуру: строка таба «Музыка» стоит под ней.
        .task {
            let mode = UserDefaults.standard.integer(forKey: "debugSearchStationTap")
            guard mode > 0 else { return }
            try? await Task.sleep(for: .milliseconds(1500))
            guard !Task.isCancelled else { return }
            if mode == 2 {
                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            }
            play()
        }
        #endif
    }

    /// Точка касания на обложке. Тап по подписи — ближайшая к пальцу точка кромки: волна
    /// приходит с его стороны, а не гаснет, не дойдя до обложки.
    private func onCover(_ point: CGPoint) -> CGPoint {
        CGPoint(
            x: min(max(point.x - coverOrigin.x, 0), coverSize),
            y: min(max(point.y - coverOrigin.y, 0), coverSize)
        )
    }

    private func play() {
        PlayerHaptics.tap()
        actionBar.openMyVibe(station: station.recentlyStation)
        guard isWaveEnabled, actionBar.isMusicPlaying else { return }
        // Кнопка и `SpatialTapGesture` завершаются в любом порядке — точка тапа
        // к следующему проходу уже записана.
        Task { @MainActor in
            await Task.yield()
            guard actionBar.isMusicPlaying else { return }
            wave.launch(
                at: station.id,
                fallbackOrigin: CGPoint(x: coverSize / 2, y: coverSize / 2),
                time: ProcessInfo.processInfo.systemUptime
            )
        }
    }
}

// MARK: - Обложка

/// Обложка станции: иллюстрация и свечение под ней. Двигаются вместе — одним растром.
private struct SearchStationCover: View {
    let station: VibePromoStation
    let size: CGFloat
    let pulse: PromoPetalWave<String>.Pulse?

    /// Свечение — эллипс `blur bg` — в долях обложки макета (109).
    private enum Layout {
        static let glow: CGFloat = 56.0 / 109
        /// stdDeviation 40 — Figma 80 пополам, как у всех блюров проекта
        static let glowBlur: CGFloat = 40.0 / 109
        static let glowOpacity = 0.5
        /// Поле растра под размытый край: дальше от свечения не остаётся и 1/255.
        static let glowOutset: CGFloat = 53.5 / 109
    }

    var body: some View {
        let outset = size * Layout.glowOutset
        PromoStationArtwork(station: station, size: size)
            .background { glow(outset: outset) }
            .modifier(LiftWave(
                trigger: pulse?.trigger ?? 0,
                origin: pulse?.origin ?? .zero,
                enabled: HomePresentationSettings.shared.promoLiftWaveEnabled,
                overflow: EdgeInsets(top: outset, leading: outset, bottom: outset, trailing: outset),
                scale: size / PromoStationArtwork.base
            ))
            .accessibilityHidden(true)
    }

    /// Сведено в растр: блюр не пересчитывается на кадрах скролла и пульса — меняется
    /// только прозрачность готового растра. Пульс — от того же `trigger`, что волна:
    /// стартуют одним апдейтом, свечение идёт дольше (`SearchStationGlowPulse`).
    private func glow(outset: CGFloat) -> some View {
        let trigger = pulse?.trigger ?? 0
        return Circle()
            .fill(station.fill)
            .frame(width: size * Layout.glow, height: size * Layout.glow)
            .blur(radius: size * Layout.glowBlur)
            .frame(width: size + outset * 2, height: size + outset * 2)
            .drawingGroup()
            .modifier(SearchStationGlowPulse(
                phase: Double(trigger),
                rest: Layout.glowOpacity,
                peak: SearchStationWaveConfig.glowPeakOpacity
            ))
            .animation(.linear(duration: SearchStationWaveConfig.glowDuration), value: trigger)
            .allowsHitTesting(false)
    }
}
