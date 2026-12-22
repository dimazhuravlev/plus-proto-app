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

/// Кнопка станции — одна на карточку сетки и строку таба. Своего экрана у станции нет:
/// тап включает её волну, выдача остаётся на месте; повторный — пауза и снова запуск,
/// как у станции промо. На запуске по обложке идёт волна от пальца (`LiftWave`), дальше
/// обложка плывёт, пока станция играет (`StationFlow`, правка пользователя 2026-12-22).
/// Подпись стоит.
private struct SearchStationButton<Style: ButtonStyle, Label: View>: View {
    let station: VibePromoStation
    let coverSize: CGFloat
    /// Угол обложки в координатах кнопки
    var coverOrigin: CGPoint = .zero
    let style: Style
    @ViewBuilder let label: (SearchStationCover) -> Label

    @Environment(ActionBarState.self) private var actionBar
    @State private var wave = PromoPetalWave<String>(duration: LiftWaveConfig.duration)
    /// Как у остальных карточек сетки (`MosaicMotion.contentAppear`).
    @State private var isContentShown = false

    private var isWaveEnabled: Bool { HomePresentationSettings.shared.promoLiftWaveEnabled }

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

    @Environment(ActionBarState.self) private var actionBar
    @State private var isOnScreen = true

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
            .modifier(StationFlow(isActive: isPlaying && isSeen, side: size, outset: outset))
            .modifier(LiftWave(
                trigger: pulse?.trigger ?? 0,
                origin: pulse?.origin ?? .zero,
                enabled: HomePresentationSettings.shared.promoLiftWaveEnabled,
                overflow: EdgeInsets(top: outset, leading: outset, bottom: outset, trailing: outset),
                scale: size / PromoStationArtwork.base
            ))
            .onScrollVisibilityChange(threshold: 0.01) { isOnScreen = $0 }
            .accessibilityHidden(true)
    }

    /// Играет именно эта станция — откуда бы её ни включили.
    private var isPlaying: Bool {
        actionBar.isMusicPlaying && actionBar.music?.vibeStation?.id == station.id
    }

    /// Уехала из ленты или под плеером (музыка ложится поверх, экран не уходит) — кадры
    /// не тратим.
    private var isSeen: Bool { isOnScreen && actionBar.contentPlayer == nil }

    /// Сведено в растр: блюр не пересчитывается на кадрах скролла.
    private func glow(outset: CGFloat) -> some View {
        Circle()
            .fill(station.fill)
            .frame(width: size * Layout.glow, height: size * Layout.glow)
            .blur(radius: size * Layout.glowBlur)
            .frame(width: size + outset * 2, height: size + outset * 2)
            .drawingGroup()
            .opacity(Layout.glowOpacity)
            .allowsHitTesting(false)
    }
}
