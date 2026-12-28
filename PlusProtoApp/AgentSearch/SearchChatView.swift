import SwiftUI
import VariableBlur

/// Раскладка ленты агентского поиска. Макета ленты нет (решение пользователя 2026-12-25:
/// собираем из существующих компонентов) — поля и зазоры взяты у выдачи поиска и аннотации
/// книги; реплика пользователя — по аналогии, без макета.
private enum ChatLayout {
    /// Боковые поля — как у выдачи поиска
    static let side: CGFloat = 16
    /// Первая реплика — под статус-баром, как заголовки выдачи
    static let top: CGFloat = 8
    /// Зазор между низом ленты и верхом поднятого бара — как у выдачи
    static let barGap: CGFloat = 12
    /// Между ходами
    static let turnGap: CGFloat = 32
    /// Между абзацами и перед блоком текста — как у аннотации книги (`BookScreen`)
    static let paragraphGap: CGFloat = 16
    /// Комментарий к треку → строка трека; карточка → абзац о ней. Со своим полем строки
    /// (8) выходит 12 от обложки до текста
    static let noteGap: CGFloat = 4
    /// Абзац → следующая карточка, сверх её собственных 16: карточка начинает новую пару
    /// «вещь — рассказ о ней», и абзац над ней стоит дальше (24), чем от своей карточки
    /// (12), — правка пользователя 2026-12-25: раньше было наоборот, 16 и 24
    static let cardGap: CGFloat = 8
    /// Заголовок раздела ответа: от блока над ним и до абзаца под ним. Заголовок относится
    /// к тексту под собой и стоит к нему втрое ближе, чем к тексту над собой (правка
    /// пользователя 2026-12-28: было 18 сверху и 30 снизу — заголовок лип к чужому
    /// абзацу). Числа без макета.
    static let headingTop: CGFloat = 24
    static let headingGap: CGFloat = 8
    /// Реплика пользователя: поля текста, скругление и минимальное поле слева
    static let bubblePaddingH: CGFloat = 14
    static let bubblePaddingV: CGFloat = 10
    static let bubbleRadius: CGFloat = 20
    static let bubbleLeading: CGFloat = 64
    /// Подсказки продолжения
    static let suggestionGap: CGFloat = 8
}

/// Пресеты пустой ленты. Макета нет (решения пользователя 2026-12-25: плашки каруселью
/// над полем, текст не длиннее двух строк, высота у всех одна) — подложка и текст взяты
/// у кнопок подсказок (`PlusButton` secondary, M), скругление, поля и шаг — у реплики
/// и подсказок ленты.
private enum PresetLayout {
    /// Строка шире этой переносится на вторую. Число без макета — подобрано, чтобы
    /// на экране было видно полторы-две плашки.
    static let maxLineWidth: CGFloat = 200
    /// Запас к замеру строки: ширина считается шрифтом до раскладки.
    static let measureSlack: CGFloat = 2
    static let lines = 2
    /// Высота плашки — две строки текста и поля реплики; у однострочных та же.
    static var height: CGFloat {
        PlusTextSize.textM.lineHeight * CGFloat(lines) + ChatLayout.bubblePaddingV * 2
    }
}

private enum ChatMotion {
    /// Блок встаёт в ленту: проявляется из размытия и чуть опускается на место (правка
    /// пользователя 2026-12-25: «быстро, но чтобы блюр был заметен»; прежнее появление
    /// с подъёмом на 12 было резким). Ease-out мягче обычного и 0.4 с: на сильной кривой
    /// размытие сходило бы за первые кадры, и его не было бы видно.
    static let reveal: Animation = .timingCurve(0.33, 1, 0.68, 1, duration: 0.4)
    /// Из какого размытия встаёт блок.
    static let revealBlur: CGFloat = 8
    /// Сдвиг сверху вниз — едва заметный.
    static let revealShift: CGFloat = 3
    /// Шаг между блоками: пришедшие разом встают друг за другом, а не стеной.
    static let stagger: Double = 0.1
    /// Новый ход доезжает до верха экрана — движение по экрану, сильный ease-in-out.
    static let scroll: Animation = .timingCurve(0.77, 0, 0.175, 1, duration: 0.3)
    /// Раскладка нового хода должна встать до прокрутки к нему.
    static let scrollDelay: Duration = .milliseconds(50)
}

// MARK: - Лента

/// Лента агентского поиска — на месте выдачи, пока поле в режиме «Алиса»
/// (docs/AGENT_SEARCH.md). Ходы идут сверху вниз; новый ход доезжает до верха экрана,
/// ответ печатается под ним, и лента растёт только вниз — прочитанное не едет.
struct SearchChatView: View {
    /// Уход в сущность — тот же, что из выдачи: отметка ухода, клавиатура вниз.
    let open: (EntityRoute) -> Void
    let zoom: Namespace.ID?

    @Environment(SearchChat.self) private var chat
    @Environment(SearchState.self) private var search
    @Environment(KeyboardObserver.self) private var keyboard
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Высота окна ленты — для места под последним ходом (`lastTurnMinHeight`).
    @State private var viewportHeight: CGFloat = 0

    /// Лента уходит под поле и клавиатуру, низ выкручивается из-под них — как у выдачи.
    private var bottomInset: CGFloat {
        keyboard.overlap + PlusMetrics.actionBarHeight + ChatLayout.barGap
    }

    /// Последний ход занимает не меньше окна: с этим и короткий ответ доезжает до верха
    /// экрана. Именно минимальной высотой хода, а не распоркой под ним по замеру: блок
    /// встаёт с анимацией, высота хода растёт плавно, а распорка сжималась сразу — лента
    /// на миг становилась короче окна и отскакивала назад (замер по видео 2026-12-25).
    private var lastTurnMinHeight: CGFloat {
        max(0, viewportHeight - bottomInset)
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(chat.turns) { turn in
                        ChatTurnView(turn: turn, isLast: turn.id == chat.turns.last?.id, open: open, zoom: zoom) { suggestion in
                            chat.send(suggestion, search: search)
                        }
                        .frame(minHeight: turn.id == chat.turns.last?.id ? lastTurnMinHeight : nil, alignment: .top)
                        .id(turn.id)
                    }
                }
                // Лента — во всю ширину и когда в ней нет ни одного хода: с пустым стеком
                // содержимое скролла схлопывалось, и пресеты над полем пропадали (замер
                // 2026-12-25).
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, ChatLayout.top)
                .padding(.bottom, bottomInset)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.never)
            .modifier(DismissKeyboardOnScroll())
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { viewportHeight = $0 }
            .overlay(alignment: .top) { ChatTopUnderlay() }
            .overlay(alignment: .bottom) { presets }
            .task(id: chat.turns.last?.id) {
                guard let id = chat.turns.last?.id else { return }
                try? await Task.sleep(for: ChatMotion.scrollDelay)
                guard !Task.isCancelled else { return }
                withAnimation(reduceMotion ? nil : ChatMotion.scroll) {
                    proxy.scrollTo(id, anchor: .top)
                }
            }
        }
    }
}

// MARK: - Подложка под статус-баром

/// Строки ленты уходят под статус-бар — под ним лёгкая подложка: прогрессивный блюр
/// и затемнение с теми же параметрами, что у нижней подложки в поиске (`TabBarUnderlay`:
/// блюр 8 у кромки экрана, затемнение с пиком 50 %), только ниже (правка пользователя
/// 2026-12-25). Затемнение — высотой верхней тени витрин.
///
/// Блюр кончается на 4 выше низа статус-бара и нарастает плавнее линейного (вторая
/// правка того же дня: «чуть поджать по высоте, переход плавнее»). Плавность — двумя
/// слоями: слабый на всю высоту и сильный на верхней части. Размытия складываются как
/// корень из суммы квадратов радиусов: у кромки экрана выходит тот же 8, а у нижнего
/// края полоса начинается с едва заметного.
private struct ChatTopUnderlay: View {
    private enum Layout {
        static let lift: CGFloat = 4
        static let softRadius: CGFloat = 4
        static let strongRadius: CGFloat = 7
        /// Доля высоты, которую занимает сильный слой, — от верха
        static let strongShare: CGFloat = 0.6
    }

    private var blurHeight: CGFloat {
        max(0, ServiceTopNavLayout.topSafeArea - Layout.lift)
    }

    var body: some View {
        ZStack(alignment: .top) {
            VariableBlurView(maxBlurRadius: Layout.softRadius, direction: .blurredTopClearBottom)
                .frame(height: blurHeight)
            VariableBlurView(maxBlurRadius: Layout.strongRadius, direction: .blurredTopClearBottom)
                .frame(height: blurHeight * Layout.strongShare)

            PlusGradient.bottomUnderlay(peak: ServiceTopNavLayout.topShadePeak)
                .scaleEffect(y: -1)
                .frame(height: ServiceTopNavLayout.topShadeHeight)
        }
        .frame(maxWidth: .infinity)
        // Кадр ленты — безопасная зона: подложка начинается от физического верха экрана.
        .offset(y: -ServiceTopNavLayout.topSafeArea)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - Пресеты

private extension SearchChatView {
    /// Пресеты пустой ленты — плашки над полем (`ChatPresets`): те же кнопки и тот же
    /// зазор до бара, что у подсказок продолжения и низа ленты. Едут с полем: клавиатура
    /// меняет отступ в своей же анимации. С первым ходом гаснут — на месте, без сдвига:
    /// лента дальше растёт сверху.
    var presets: some View {
        ZStack {
            if chat.isEmpty, !ChatPresets.queries.isEmpty {
                AnswerSuggestions(options: ChatPresets.queries) { preset in
                    chat.send(preset, search: search)
                    // Как по «Найти»: ответ читают без клавиатуры.
                    keyboard.dismissSmoothly()
                }
                // Нижнее поле лент под хром (`AppRootView`) едет по environment и до этой
                // карусели: она не внутри ленты. Здесь оно подняло бы плашки над полем.
                .contentMargins(.bottom, 0, for: .scrollContent)
                .transition(.opacity)
            }
        }
        .padding(.bottom, presetsBottom)
        .animation(ChatMotion.reveal, value: chat.isEmpty)
    }

    /// От низа слоя (нижняя безопасная зона, как у остальных состояний выдачи) до низа
    /// плашек: всё занятое снизу (`SearchStateMotion.bottomInset`), с клавиатурой — ещё
    /// поле над ней, и зазор до поля.
    private var presetsBottom: CGFloat {
        let bar = keyboard.isUp ? PlusChromeMetrics.focusKeyboardGap + PlusMetrics.actionBarHeight : 0
        return SearchStateMotion.bottomInset(keyboard) + bar + ChatLayout.barGap
    }
}

/// Плашка запроса — пресет пустой ленты или подсказка под ответом: одна строка или две,
/// высота у всех одна. Длинный текст делится
/// на две строки поровну — ширину задаёт более длинная из них, и третьей строки
/// не бывает.
private struct PresetCard: View {
    let text: String
    let action: () -> Void

    var body: some View {
        Button {
            PlayerHaptics.tap()
            action()
        } label: {
            Text(text)
                .plusText(.textM, .semibold)
                .foregroundStyle(Color.fillOne)
                .multilineTextAlignment(.leading)
                .lineLimit(PresetLayout.lines)
                .frame(width: Self.lineWidth(for: text), alignment: .leading)
                .padding(.horizontal, ChatLayout.bubblePaddingH)
                .frame(height: PresetLayout.height)
                .glassSurface(
                    RoundedRectangle(cornerRadius: ChatLayout.bubbleRadius, style: .continuous),
                    blur: PlusMetrics.buttonBlur,
                    fill: .buttonsSecondary,
                    border: SecondaryButtonBorder.color,
                    borderWidth: SecondaryButtonBorder.width
                )
        }
        .buttonStyle(PressScaleButtonStyle(pressedScale: PressMotion.textButtonScale))
        .accessibilityLabel(text)
    }

    /// Ширина строки текста: короткий пресет — в одну строку как есть; длинный — в две,
    /// с переносом по словам там, где длинная из двух строк выходит короче всего.
    private static func lineWidth(for text: String) -> CGFloat {
        let font = PlusTextSize.textM.uiFont(.semibold)
        func width(_ string: String) -> CGFloat {
            ceil((string as NSString).size(withAttributes: [.font: font]).width)
        }
        let single = width(text)
        guard single > PresetLayout.maxLineWidth else { return single + PresetLayout.measureSlack }
        let words = text.split(separator: " ").map(String.init)
        let balanced = (1..<max(words.count, 1)).map { split in
            max(width(words[..<split].joined(separator: " ")), width(words[split...].joined(separator: " ")))
        }.min() ?? single
        return balanced + PresetLayout.measureSlack
    }
}

// MARK: - Ход

private struct ChatTurnView: View {
    let turn: ChatTurn
    /// Последний ход ленты: подсказки продолжения показываются только у него (правка
    /// пользователя 2026-12-25).
    let isLast: Bool
    let open: (EntityRoute) -> Void
    let zoom: Namespace.ID?
    let onSuggestion: (String) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Сколько блоков уже показано: ответ встаёт блок за блоком, как он устроен, — абзац,
    /// карточка, следующий абзац (правка пользователя 2026-12-25; прежде абзац печатался
    /// по словам, а остальное вставало разом).
    @State private var revealed: Int
    @State private var lastReveal = Date.distantPast

    init(
        turn: ChatTurn,
        isLast: Bool,
        open: @escaping (EntityRoute) -> Void,
        zoom: Namespace.ID?,
        onSuggestion: @escaping (String) -> Void
    ) {
        self.turn = turn
        self.isLast = isLast
        self.open = open
        self.zoom = zoom
        self.onSuggestion = onSuggestion
        // Ход, законченный до появления вью (ленту открыли заново), стоит сразу весь.
        _revealed = State(initialValue: turn.isFinished ? .max : 0)
    }

    /// Блок проявляется из размытия и опускается на место; с «уменьшением движения» —
    /// только прозрачность. Уходит сразу: убирают блоки без анимации.
    private var reveal: AnyTransition {
        guard !reduceMotion else { return .opacity }
        return .asymmetric(
            insertion: .modifier(active: BlockReveal(isHidden: true), identity: BlockReveal(isHidden: false)),
            removal: .identity
        )
    }

    /// Показать пришедшие блоки по одному. Шаг держится и тогда, когда блоки приходят
    /// чаще него: считается от прошлого появления.
    private func revealPending() async {
        let count = shownBlocks.count
        // Блоков стало меньше — ответ отброшен или ушли подсказки: счёт не обгоняет ленту.
        if revealed != .max, revealed > count { revealed = count }
        while revealed < shownBlocks.count {
            let wait = ChatMotion.stagger - Date.now.timeIntervalSince(lastReveal)
            if wait > 0 {
                try? await Task.sleep(for: .seconds(wait))
                guard !Task.isCancelled else { return }
            }
            lastReveal = .now
            withAnimation(ChatMotion.reveal) { revealed += 1 }
        }
    }

    /// Блоки хода с их местом в ответе. У прежних ходов подсказок продолжения нет:
    /// они уходят в тот же миг, когда в ленту встаёт новая реплика, — сразу, без
    /// анимации и без сдвига прочитанного: подсказки стоят в ходе последними, и ниже
    /// них только новая реплика, которая в этот миг и появляется.
    private var shownBlocks: [(offset: Int, element: AnswerBlock)] {
        Array(turn.blocks.enumerated()).filter { _, block in
            if case .suggestions = block { return isLast }
            return true
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ChatQueryBubble(text: turn.query)

            if let status = turn.status {
                ChatStatusLine(text: status)
                    // Уходит сразу: на его место встаёт первый блок, а две строки в одном
                    // месте — нахлёст. Сразу — значит и без анимации в транзакции (ниже):
                    // с ней уходящая строка стояла бы на месте всю её длительность.
                    .transition(.asymmetric(insertion: .opacity, removal: .identity))
            }

            ForEach(shownBlocks.prefix(revealed), id: \.offset) { index, block in
                AnswerBlockView(
                    block: block,
                    previous: index > 0 ? turn.blocks[index - 1] : nil,
                    open: open,
                    zoom: zoom,
                    onSuggestion: onSuggestion
                )
                    .transition(reveal)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, ChatLayout.turnGap)
        // Статус проявляется, а уходит без анимации.
        .animation(turn.status == nil ? nil : ChatMotion.reveal, value: turn.status == nil)
        .task(id: shownBlocks.count) { await revealPending() }
    }
}

/// Скрытое состояние блока перед появлением (`ChatMotion`).
private struct BlockReveal: ViewModifier {
    let isHidden: Bool

    func body(content: Content) -> some View {
        content
            .opacity(isHidden ? 0 : 1)
            .blur(radius: isHidden ? ChatMotion.revealBlur : 0)
            .offset(y: isHidden ? -ChatMotion.revealShift : 0)
    }
}

/// Реплика пользователя — пилюля справа.
private struct ChatQueryBubble: View {
    let text: String

    var body: some View {
        Text(text)
            .plusText(.textM, .medium)
            .foregroundStyle(Color.fillOne)
            .multilineTextAlignment(.leading)
            .padding(.horizontal, ChatLayout.bubblePaddingH)
            .padding(.vertical, ChatLayout.bubblePaddingV)
            .background(
                RoundedRectangle(cornerRadius: ChatLayout.bubbleRadius, style: .continuous)
                    .fill(Color.buttonsPrimary)
            )
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.leading, ChatLayout.bubbleLeading)
            .padding(.trailing, ChatLayout.side)
            .accessibilityLabel("Вы: \(text)")
    }
}

/// Чем заняты, пока ответа нет. Статичная строка: бегущие точки читались бы как зависание.
private struct ChatStatusLine: View {
    let text: String

    /// Слева от фразы — иконка Алисы из поля поиска, уменьшенная под строку (правка
    /// пользователя 2026-12-25). Макета нет: контур — чуть ниже строки Text M, зазор —
    /// как между иконкой и текстом у кнопок.
    private enum Layout {
        /// Холст иконки: в поле поиска 46 при контуре 26 — здесь контур 18.
        static let canvas: CGFloat = 32
        /// Место иконки в строке — по её контуру, холст выходит за него оверлеем.
        static let glyph: CGFloat = 18
        static let gap: CGFloat = 8
        /// Морфинг иконки (вторая правка пользователя 2026-12-25: без света и смены
        /// цвета, только форма; волна идёт по кругу без остановки). Горб обходит иконку
        /// по часовой стрелке, и контур выпячивается там, где он сейчас
        /// (`Shaders/OrbitMorph.metal`). Оборот — 1.8 с, ровным ходом: это ожидание.
        static let period: Double = 1.8
        /// Насколько контур выходит наружу на гребне — доля расстояния от центра.
        static let amplitude: Float = 0.22
        /// Угловая ширина горба, радианы.
        static let spread: Float = 0.8
        /// Запас выборки шейдера: смещение у края холста.
        static let reach: CGFloat = 5
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: Layout.gap) {
            Color.clear
                .frame(width: Layout.glyph, height: Layout.glyph)
                .overlay {
                    // С «уменьшением движения» иконка стоит.
                    TimelineView(.animation(paused: reduceMotion)) { timeline in
                        let seconds = timeline.date.timeIntervalSinceReferenceDate
                        let turn = seconds.truncatingRemainder(dividingBy: Layout.period) / Layout.period
                        AlisaIcon(canvas: Layout.canvas)
                            .distortionEffect(
                                ShaderLibrary.orbitMorph(
                                    .float2(CGPoint(x: Layout.canvas / 2, y: Layout.canvas / 2)),
                                    .float(Float(turn * 2 * .pi)),
                                    .float(Layout.amplitude),
                                    .float(Layout.spread)
                                ),
                                maxSampleOffset: CGSize(width: Layout.reach, height: Layout.reach),
                                isEnabled: !reduceMotion
                            )
                    }
                }
                .accessibilityHidden(true)
            Text(text)
                .plusText(.textM, .medium)
                .foregroundStyle(Color.fillSubtitle)
        }
        .padding(.horizontal, ChatLayout.side)
        .padding(.top, ChatLayout.paragraphGap)
    }
}

// MARK: - Блоки

/// Рендер блока ответа. Каждый блок — из существующих компонентов: строки выдачи,
/// карусели витрин, заголовок секции, кнопки ДС.
private struct AnswerBlockView: View {
    let block: AnswerBlock
    /// Блок над этим. От него зависит отступ: абзац после карточки — рассказ о ней и стоит
    /// к ней вплотную, а карточка после абзаца начинает следующую пару и отходит от него.
    let previous: AnswerBlock?
    let open: (EntityRoute) -> Void
    let zoom: Namespace.ID?
    let onSuggestion: (String) -> Void

    private var followsItem: Bool {
        if case .item = previous { return true }
        return false
    }

    private var followsText: Bool {
        if case .text = previous { return true }
        return false
    }

    private var followsHeading: Bool {
        if case .heading = previous { return true }
        return false
    }

    /// Абзац после карточки — рассказ о ней, после заголовка — его текст: оба вплотную.
    private var paragraphTop: CGFloat {
        if followsItem { return ChatLayout.noteGap }
        if followsHeading { return ChatLayout.headingGap }
        return ChatLayout.paragraphGap
    }

    var body: some View {
        switch block {
        case .text(let text):
            paragraph(text, color: .fillFour, top: paragraphTop)
        case .heading(let title):
            // Заголовок первым блоком ответа — без отбивки раздела: над ним только реплика.
            AnswerHeading(title: title, top: previous == nil ? ChatLayout.paragraphGap : ChatLayout.headingTop)
        case .item(let hit):
            AnswerRows(hits: [hit], open: open, zoom: zoom)
                .padding(.top, followsText ? ChatLayout.cardGap : 0)
        case .carousel(let kind, let title, let hits):
            AnswerCarousel(kind: kind, title: title, hits: hits, open: open)
        case .tracks(let tracks):
            VStack(alignment: .leading, spacing: 0) {
                ForEach(tracks) { track in
                    if let note = track.note {
                        // Комментарий к первому треку сразу под заголовком — его текст.
                        paragraph(
                            note,
                            color: .fillFour,
                            top: followsHeading && track.id == tracks.first?.id ? ChatLayout.headingGap : ChatLayout.paragraphGap
                        )
                        .padding(.bottom, ChatLayout.noteGap)
                    }
                    AnswerRows(hits: [track.hit], open: open, zoom: zoom)
                }
            }
        case .suggestions(let options):
            AnswerSuggestions(options: options, onSelect: onSuggestion)
        case .notice(let text):
            paragraph(text, color: .fillSubtitle, top: ChatLayout.paragraphGap)
        }
    }

    /// Абзац — как аннотация книги: Text M Medium, для длинного текста Fill/Four.
    private func paragraph(_ text: String, color: Color, top: CGFloat) -> some View {
        Text(text)
            .plusText(.textM, .medium)
            .foregroundStyle(color)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, ChatLayout.side)
            .padding(.top, top)
    }
}

/// Айтемы строками — те же строки, что в табах выдачи (`SearchTabRows`): обложка, подпись
/// с типом, у трека play на обложке, у фильма «Смотреть», сердце справа.
private struct AnswerRows: View {
    let hits: [SearchHit]
    let open: (EntityRoute) -> Void
    let zoom: Namespace.ID?

    var body: some View {
        if let kind = hits.first?.kind.domain {
            VStack(spacing: 0) {
                SearchTabRows(
                    kind: kind,
                    results: SearchState.TabResults(
                        kind: kind,
                        text: "",
                        revision: 0,
                        hits: hits,
                        wizard: nil,
                        unwatchable: [],
                        personCounts: [:]
                    ),
                    filter: .all,
                    open: open,
                    zoom: zoom
                )
            }
        }
    }
}

/// Ряд айтемов одного раздела — общими каруселями витрин: постеры Кино, книги, карточки
/// музыки. Без шеврона: полного списка за заголовком нет.
private struct AnswerCarousel: View {
    let kind: SearchState.Section.Kind
    let title: String
    let hits: [SearchHit]
    let open: (EntityRoute) -> Void

    @Environment(SearchState.self) private var search
    @Environment(ActionBarState.self) private var actionBar

    var body: some View {
        switch kind {
        case .music: music
        case .movies: movies
        case .books: books
        }
    }

    /// Переход из карточки — тот же выбор из выдачи, что в поиске: в «Искали недавно».
    private func open(_ route: EntityRoute, from hits: [SearchHit]) {
        if let hit = hits.first(where: { $0.route == route }) { search.remember(hit) }
        open(route)
    }

    @ViewBuilder
    private var movies: some View {
        // Постером встаёт всё, у чего есть экран: фильмы и персоны раздела.
        let shown = hits.filter { $0.route != nil }
        let titles = shown.compactMap { hit in
            hit.route.map { CinemaCatalog.Title(id: hit.id, title: hit.title, poster: hit.artwork, route: $0) }
        }
        if !titles.isEmpty {
            CinemaPosterCarousel(title: title, titles: titles, showsChevron: false) { route in
                open(route, from: shown)
            }
        }
    }

    @ViewBuilder
    private var books: some View {
        // Карусель книг ведёт на экран книги по её id — персоны и аудиокниги раздела
        // (у них другой экран) сюда не попадают.
        let shown = hits.filter { hit in
            if case .book = hit.route { return hit.artwork != nil }
            return false
        }
        let items: [BooksHomeCatalog.Book] = shown.compactMap { hit in
            guard case .book(let ref) = hit.route, let cover = hit.artwork else { return nil }
            return BooksHomeCatalog.Book(id: ref.id, title: hit.title, author: hit.subtitle, cover: cover, aspect: hit.artworkAspect)
        }
        if !items.isEmpty {
            BooksCarousel(title: title, books: items, showsChevron: false) { route in
                open(route, from: shown)
            }
        }
    }

    @ViewBuilder
    private var music: some View {
        let shown = hits.filter { $0.route != nil || $0.kind == .track }
        let width = MusicCarouselFit.small.cardWidth
        let zoomSources = shown.firstPerRouteIDs
        if !shown.isEmpty {
            ServiceCarousel(
                title: title,
                // Круг исполнителя и квадрат альбома стоят в одном ряду — высота по большему.
                cardHeight: max(
                    MusicCardLayout.height(.small, width: width, shape: .square),
                    MusicCardLayout.height(.small, width: width, shape: .circle)
                ),
                showsChevron: false
            ) {
                ForEach(shown) { hit in
                    Button {
                        search.remember(hit)
                        if let route = hit.route {
                            open(route)
                        } else {
                            // Трек без альбома тапом играет — как в выдаче.
                            playSearchTrack(hit, queue: shown.filter { $0.kind == .track }, actionBar: actionBar)
                        }
                    } label: {
                        MusicCard(
                            size: .small,
                            width: width,
                            shape: hit.kind.isRoundArtwork ? .circle : .square,
                            cover: hit.artwork,
                            title: hit.title,
                            subtitle: hit.subtitle.isEmpty ? nil : hit.subtitle,
                            zoomRoute: zoomSources.contains(hit.id) ? hit.route : nil
                        )
                    }
                    .buttonStyle(PressScaleButtonStyle(pressedScale: PressMotion.cardScale))
                }
            }
        }
    }
}

/// Карусель плашек-запросов: подсказки продолжения под ответом и пресеты пустой ленты —
/// одни и те же плашки (`PresetCard`; правка пользователя 2026-12-25: «ровно такого же
/// дизайна»). Тап отправляет текст следующим запросом.
private struct AnswerSuggestions: View {
    let options: [String]
    let onSelect: (String) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: ChatLayout.suggestionGap) {
                ForEach(options, id: \.self) { option in
                    PresetCard(text: option) {
                        onSelect(option)
                    }
                }
            }
            .padding(.horizontal, ChatLayout.side)
        }
        .scrollIndicators(.hidden)
        .padding(.top, ChatLayout.paragraphGap)
    }
}

/// Заголовок раздела ответа — стиль шапки секции (`EntitySectionHeader`, Headline S), но
/// во столько строк, сколько нужно: агент пишет заголовки фразой, и в одну строку они
/// обрезались троеточием (правка пользователя 2026-12-28).
private struct AnswerHeading: View {
    let title: String
    /// Отступ от блока над заголовком. Снизу своего отступа нет — его даёт блок под ним
    /// (`ChatLayout.headingGap` у абзаца).
    let top: CGFloat

    var body: some View {
        Text(title)
            .plusHeadline(.s)
            .foregroundStyle(Color.fillOne)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
            .padding(.top, top)
            .padding(.horizontal, ChatLayout.side)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
