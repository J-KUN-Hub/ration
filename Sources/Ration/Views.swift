import AppKit
import RationCore
import SwiftUI

// MARK: - Shared vocabulary

/// Every size is expressed relative to a text style, so the whole widget follows
/// the system text size. Fixed 9-11pt fonts cannot be enlarged at all.
extension Font {
    static let panelName = Font.system(.callout).weight(.bold)
    static let panelNote = Font.system(.caption2).weight(.medium)
    static let rowLabel = Font.system(.caption).weight(.medium)
    static let rowState = Font.system(.caption2).weight(.semibold)
    static let rowValue = Font.system(.footnote, design: .monospaced).weight(.semibold)
    static let rowCaption = Font.system(.caption2)
    static let controlLabel = Font.system(.caption)
    static let fineprint = Font.system(.caption2)
    static let consoleBody = Font.system(.caption, design: .monospaced)
    static let consoleBar = Font.system(.caption, design: .monospaced).weight(.bold)
}

/// "62% 남음" or "사용량 없음" — one phrasing for screen readers everywhere.
func spokenRemaining(_ remaining: Double?) -> String {
    remaining.map { fmtPercent($0) + " 남음" } ?? "사용량 없음"
}

/// Accent that stays legible on a dark themed card.
///
/// `Pressure.textColor` resolves against the SYSTEM appearance, not against the
/// card it is drawn on. On a light system the dark-blended variant would land on
/// a near-black themed panel at roughly 2:1. Dark surfaces ask for the
/// light-blended variant explicitly.
func pressureOnDark(_ pressure: Pressure) -> Color {
    Color(nsColor: pressure.baseColor.blended(withFraction: 0.15, of: .white) ?? pressure.baseColor)
}

/// Caption colour that follows the surface rather than the system appearance.
func captionStyle(onDark: Bool) -> AnyShapeStyle {
    onDark ? AnyShapeStyle(Color.white.opacity(0.66)) : AnyShapeStyle(HierarchicalShapeStyle.secondary)
}

// MARK: - Panel data

/// Everything one provider contributes to the popover, resolved once so all
/// themes render the same facts from the same source.
struct ProviderPanel: Identifiable {
    let provider: Provider
    let plan: String?
    let windows: [UsageWindow]
    let remaining: Double?
    let sampleAge: String
    let isStale: Bool
    let error: String?

    var id: Provider { provider }

    init(usage: ProviderUsage, plan: String?) {
        self.provider = usage.provider
        self.plan = plan
        self.windows = usage.windows
        self.remaining = usage.remainingPercent
        self.sampleAge = fmtAge(usage.sampledAt)
        self.isStale = usage.isStale()
        self.error = usage.error
    }

    /// Plan and freshness, joined. Never fabricates a plan it cannot detect.
    var note: String? {
        var parts: [String] = []
        if let plan { parts.append(plan) }
        if error == nil { parts.append(sampleAge + (isStale ? " · 오래됨" : "")) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// Reset time alone. For layouts whose gauge already states the remaining
    /// percentage, "사용 44%" is just its complement restated in fewer pixels than
    /// it costs, and it pushed the reset time onto a second line.
    func resetCaption(for window: UsageWindow) -> String {
        if window.awaitingResetConfirmation {
            return "예상 초기화 시각 경과 · 사용률 하락 확인 대기"
        }
        return fmtReset(window.resetsAt, estimate: window.resetIsEstimate) ?? "초기화 시각 미제공"
    }

    func caption(for window: UsageWindow) -> String {
        if window.awaitingResetConfirmation {
            return "마지막 확인 사용 \(fmtPercent(window.usedPercent)) · 예상 초기화 시각 경과 · 사용률 하락 확인 대기"
        }
        var value = "사용 \(fmtPercent(window.usedPercent))"
        if let reset = fmtReset(window.resetsAt, estimate: window.resetIsEstimate) {
            value += " · \(reset)"
        }
        return value
    }

    /// One spoken sentence covering every window, so no theme can hide a number
    /// from a screen reader.
    var spoken: String {
        if let error { return "\(provider.title), \(error)" }
        var parts = ["\(provider.title)"]
        if let plan { parts.append("플랜 \(plan)") }
        for window in windows {
            if window.awaitingResetConfirmation {
                parts.append("\(window.label), 확인 대기, 예상 초기화 시각 경과, 마지막 확인 \(fmtPercent(window.remainingPercent)) 남음")
            } else {
                let remaining = window.remainingPercent
                let pressure = Pressure(remaining: remaining)
                parts.append("\(window.label) \(fmtPercent(remaining)) 남음, \(pressure.word), \(caption(for: window))")
            }
        }
        parts.append("표본 \(sampleAge)")
        return parts.joined(separator: ", ")
    }
}

// MARK: - Menu bar

struct MenuBarLabel: View {
    /// The gauge is a rasterised NSImage whose outline uses labelColor. Reading
    /// colorScheme here is what makes SwiftUI rebuild it when the user switches
    /// appearance.
    @Environment(\.colorScheme) private var colorScheme
    let remaining: Double?
    let provider: Provider?
    let source: IconSource
    let awaitingResetConfirmation: Bool
    var showBadge = true

    var body: some View {
        HStack(spacing: 4) {
            Image(nsImage: gaugeImage(remainingFraction: remaining.map { $0 / 100 }))
                .accessibilityHidden(true)
            Text(text)
                .font(.system(size: 11, weight: .medium, design: .monospaced))
        }
        .accessibilityLabel(accessibilityText)
    }

    /// Names the provider whenever more than one is on screen, so a single number
    /// is never ambiguous about whose quota it describes.
    private var text: String {
        guard let remaining else { return "—" }
        guard showBadge, let provider else { return fmtPercent(remaining) }
        return "\(provider.badge) \(fmtPercent(remaining))"
    }

    private var accessibilityText: String {
        let value = awaitingResetConfirmation ? "초기화 확인 대기" : spokenRemaining(remaining)
        guard let provider else { return "\(source.label), \(value)" }
        return "\(source.label), \(provider.shortName) \(value)"
    }
}

// MARK: - Popover

struct UsagePopover: View {
    @EnvironmentObject private var store: UsageStore

    /// Only the providers this machine actually uses, unless the user overrode it.
    private var panels: [ProviderPanel] {
        store.visibleProviders.map {
            ProviderPanel(usage: store.usage(for: $0), plan: store.plan(for: $0))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if panels.isEmpty {
                NoProvidersNotice()
            } else {
                // A theme renders the whole body. Previously each theme was a
                // decorative header stacked on one shared list, so switching theme
                // changed nothing that mattered and repeated the same numbers.
                switch store.theme {
                case .original:  OriginalLayout(panels: panels)
                case .reliquary: ReliquaryLayout(panels: panels)
                case .halo:      HaloLayout(panels: panels)
                case .terminal:  TerminalLayout(panels: panels)
                case .tide:      TideLayout(panels: panels)
                }
            }

            SuppressedProvidersBar()

            Divider()

            HStack(spacing: 10) {
                Picker("메뉴바", selection: $store.source) {
                    // Offering a provider you have hidden would let you point the
                    // menu bar at something the popover refuses to show.
                    ForEach(store.selectableSources, id: \.self) { Text($0.label).tag($0) }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .accessibilityLabel("메뉴바에 표시할 공급자")

                Picker("스킨", selection: $store.theme) {
                    ForEach(WidgetTheme.allCases, id: \.self) { theme in
                        Text(theme.label).tag(theme)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .help(store.theme.summary)
                .accessibilityLabel("표시 스킨")

                Spacer(minLength: 0)

                Button { store.refresh(force: true) } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .disabled(store.isRefreshing)
                .help("지금 새로고침")
                .accessibilityLabel("지금 새로고침")

                Button("종료") { NSApplication.shared.terminate(nil) }
                    .buttonStyle(.borderless)
            }

            ProviderMenus()

            VStack(alignment: .leading, spacing: 4) {
                Toggle("한도 알림", isOn: $store.localAlertsEnabled)
                    .toggleStyle(.checkbox)
                    .font(.controlLabel)
                if let status = store.localAlertStatus {
                    Text(status)
                        .font(.fineprint)
                        .foregroundStyle(.secondary)
                }
            }

            LoginItemToggle()

            TelegramPanel()
            EmailPanel()
        }
        .padding(14)
        // Approval happens in System Settings, so the state can change while the
        // app is untouched. Re-read it every time the popover appears.
        .onAppear {
            store.refreshLoginItemState()
            store.refresh(force: true)
        }
        // Fixed rather than a range. With a flexible width every theme sized
        // itself to its own content, so TIDE opened narrower than ORIGINAL and
        // TERMINAL's captions wrapped at the narrow end of the range.
        .frame(width: 352)
        .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Shared pieces

/// Provider name plus plan and freshness. Identical in every theme; only the
/// typeface changes.
struct ProviderHeader: View {
    let panel: ProviderPanel
    var font: Font = .panelName
    var onDark = false

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(panel.provider.title)
                .font(font)
            Spacer(minLength: 6)
            if let note = panel.note {
                Text(note)
                    .font(.panelNote)
                    .foregroundStyle(captionStyle(onDark: onDark))
            }
        }
    }
}

/// Shown in place of the meters when a provider cannot be read. Says why.
struct PanelError: View {
    let message: String
    var onDark = false

    var body: some View {
        Text(message)
            .font(.rowLabel)
            .foregroundStyle(captionStyle(onDark: onDark))
    }
}

/// Window label, state word and remaining percent on one line.
struct WindowHeadline: View {
    let window: UsageWindow
    var onDark = false
    var labelFont: Font = .rowLabel

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(window.label)
                .font(labelFont)
            Spacer(minLength: 4)
            if let remaining = window.displayRemainingPercent {
                let pressure = Pressure(remaining: remaining)
                Text(pressure.word)
                    .font(.rowState)
                    .foregroundStyle(onDark ? pressureOnDark(pressure) : Color(nsColor: pressure.textColor))
                Text("\(fmtPercent(remaining)) 남음")
                    .font(.rowValue)
            } else {
                Text("확인 대기")
                    .font(.rowState)
                    .foregroundStyle(captionStyle(onDark: onDark))
                Text("—")
                    .font(.rowValue)
            }
        }
    }
}

// MARK: - Gauges

/// Right-anchored capsule. Spending opens empty space from left to right, the
/// same direction as the menu bar battery.
struct HorizontalGauge: View {
    let remaining: Double?
    var height: CGFloat = 8
    var onDark = false

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .trailing) {
                Capsule().fill(onDark ? Color.white.opacity(0.14) : Color.primary.opacity(0.12))
                if let remaining {
                    let fraction = max(0, min(remaining / 100, 1))
                    Capsule()
                        .fill(Color(nsColor: Pressure(remaining: remaining).fillColor))
                        // Keep a sliver visible while any quota remains.
                        .frame(width: fraction > 0 ? max(proxy.size.width * fraction, 7) : 0)
                }
            }
        }
        .frame(height: height)
    }
}

/// RELIQUARY's vessel. Unknown quota draws no liquid at all rather than an empty
/// vessel, which would read as "you are out".
struct OrbGauge: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let remaining: Double?
    let tint: Color
    let diameter: CGFloat

    private var fraction: Double { min(max((remaining ?? 0) / 100, 0), 1) }

    var body: some View {
        ZStack {
            Circle()
                .fill(Color.black.opacity(0.48))
                .overlay {
                    GeometryReader { proxy in
                        VStack(spacing: 0) {
                            Spacer(minLength: 0)
                            LinearGradient(colors: [tint.opacity(0.96), tint.opacity(0.52)],
                                           startPoint: .top, endPoint: .bottom)
                                .frame(height: proxy.size.height * (remaining == nil ? 0 : fraction))
                        }
                        .clipShape(Circle().inset(by: 3))
                    }
                }
                .overlay {
                    Circle()
                        .fill(RadialGradient(colors: [.white.opacity(0.30), .clear],
                                             center: .init(x: 0.32, y: 0.22),
                                             startRadius: 1, endRadius: 22))
                        .padding(3)
                        .allowsHitTesting(false)
                }
            Circle()
                .stroke(AngularGradient(colors: [Color(red: 0.98, green: 0.84, blue: 0.52),
                                                 Color(red: 0.35, green: 0.20, blue: 0.08),
                                                 Color(red: 0.94, green: 0.70, blue: 0.30),
                                                 Color(red: 0.98, green: 0.84, blue: 0.52)],
                                        center: .center),
                        lineWidth: 3)
            Text(remaining.map { "\(Int($0))" } ?? "—")
                .font(.system(.caption, design: .monospaced).weight(.bold))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.85), radius: 1, y: 1)
        }
        .frame(width: diameter, height: diameter)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.45), value: fraction)
    }
}

/// HALO's ring. Draws no arc when the quota is unknown.
struct RingGauge: View {
    let remaining: Double?
    let diameter: CGFloat
    var lineWidth: CGFloat = 5

    var body: some View {
        ZStack {
            Circle().stroke(.primary.opacity(0.12), lineWidth: lineWidth)
            // The minimum sliver exists so "almost out" still reads. At exactly
            // zero there is nothing left to show, and a stray red dot on an empty
            // ring reads as "a little remains".
            if let remaining, remaining > 0 {
                Circle()
                    .trim(from: 0, to: max(0.02, min(remaining / 100, 1)))
                    .stroke(Color(nsColor: Pressure(remaining: remaining).fillColor),
                            style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            Text(remaining.map { "\(Int($0))" } ?? "—")
                .font(.system(.caption2, design: .monospaced).weight(.bold))
        }
        .frame(width: diameter, height: diameter)
    }
}

/// TIDE's reservoir. Fills from the bottom, which is the same reading as the
/// battery: what you see is what is left.
struct ColumnGauge: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let remaining: Double?
    let height: CGFloat
    var width: CGFloat = 24

    private var fraction: Double { min(max((remaining ?? 0) / 100, 0), 1) }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        return ZStack(alignment: .bottom) {
            shape.fill(Color.primary.opacity(0.10))
            if let remaining {
                let fill = Color(nsColor: Pressure(remaining: remaining).fillColor)
                GeometryReader { proxy in
                    VStack(spacing: 0) {
                        Spacer(minLength: 0)
                        LinearGradient(colors: [fill.opacity(0.75), fill],
                                       startPoint: .top, endPoint: .bottom)
                            .frame(height: fraction > 0 ? max(proxy.size.height * fraction, 5) : 0)
                    }
                }
                .clipShape(shape)
            } else {
                Text("—")
                    .font(.system(.caption2, design: .monospaced).weight(.bold))
                    .foregroundStyle(.secondary)
                    .frame(maxHeight: .infinity)
            }
            shape.stroke(Color.primary.opacity(0.18), lineWidth: 1)
        }
        .frame(width: width, height: height)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.4), value: fraction)
    }
}

/// TERMINAL's bar, drawn with block characters. Filled cells sit on the RIGHT so
/// the drain direction matches every other meter in the app.
///
/// The two halves are returned separately because they must not share a colour.
/// Tinting the whole string by pressure painted all fourteen cells red at 0%,
/// which read as a full red bar — the exact opposite of empty.
func blockBar(remaining: Double?, cells: Int = 14) -> (empty: String, filled: String) {
    guard let remaining else { return (String(repeating: "·", count: cells), "") }
    let clamped = min(max(remaining, 0), 100) / 100
    var filled = Int((clamped * Double(cells)).rounded())
    if clamped > 0 { filled = max(filled, 1) }   // never hide the last sliver
    return (String(repeating: "░", count: cells - filled), String(repeating: "█", count: filled))
}

// MARK: - ORIGINAL

/// Plain list, one horizontal meter per window. The old "AI USAGE / 사용 가능량"
/// banner is gone: it repeated the numbers shown below it.
struct OriginalLayout: View {
    let panels: [ProviderPanel]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(panels.enumerated()), id: \.element.id) { index, panel in
                if index > 0 { Divider() }
                VStack(alignment: .leading, spacing: 8) {
                    ProviderHeader(panel: panel)
                    if let error = panel.error {
                        PanelError(message: error)
                    } else {
                        ForEach(Array(panel.windows.enumerated()), id: \.offset) { _, window in
                            VStack(alignment: .leading, spacing: 4) {
                                WindowHeadline(window: window)
                                HorizontalGauge(remaining: window.displayRemainingPercent)
                                Text(panel.caption(for: window))
                                    .font(.rowCaption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(panel.spoken)
            }
        }
    }
}

// MARK: - RELIQUARY

/// Ornate dark card. One vessel per window, so Claude shows two and Codex one.
struct ReliquaryLayout: View {
    @ScaledMetric(relativeTo: .callout) private var orbDiameter: CGFloat = 46
    let panels: [ProviderPanel]

    private func tint(_ provider: Provider) -> Color {
        provider == .codex
            ? Color(red: 0.04, green: 0.66, blue: 0.47)
            : Color(red: 0.86, green: 0.38, blue: 0.23)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("RELIQUARY")
                    .font(.system(.caption2, design: .serif).weight(.bold))
                    .tracking(2)
                    .foregroundStyle(Color(red: 0.92, green: 0.76, blue: 0.42))
                Spacer()
                Text("LIMIT VIGIL")
                    .font(.system(.caption2, design: .serif))
                    .foregroundStyle(.white.opacity(0.5))
            }

            ForEach(Array(panels.enumerated()), id: \.element.id) { index, panel in
                if index > 0 {
                    Rectangle()
                        .fill(Color(red: 0.75, green: 0.54, blue: 0.26).opacity(0.35))
                        .frame(height: 1)
                }
                VStack(alignment: .leading, spacing: 7) {
                    ProviderHeader(panel: panel,
                                   font: .system(.footnote, design: .serif).weight(.bold),
                                   onDark: true)
                    if let error = panel.error {
                        PanelError(message: error, onDark: true)
                    } else {
                        ForEach(Array(panel.windows.enumerated()), id: \.offset) { _, window in
                            HStack(alignment: .center, spacing: 10) {
                                OrbGauge(remaining: window.displayRemainingPercent,
                                         tint: tint(panel.provider),
                                         diameter: orbDiameter)
                                VStack(alignment: .leading, spacing: 2) {
                                    WindowHeadline(window: window, onDark: true,
                                                   labelFont: .system(.caption, design: .serif).weight(.medium))
                                    Text(panel.caption(for: window))
                                        .font(.rowCaption)
                                        .foregroundStyle(captionStyle(onDark: true))
                                }
                            }
                        }
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(panel.spoken)
            }
        }
        .foregroundStyle(.white)
        .padding(14)
        .background(
            LinearGradient(colors: [Color(red: 0.16, green: 0.08, blue: 0.06),
                                    Color(red: 0.07, green: 0.06, blue: 0.09)],
                           startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color(red: 0.75, green: 0.54, blue: 0.26).opacity(0.72), lineWidth: 1)
        }
    }
}

// MARK: - HALO

/// Airy card. One ring per window.
struct HaloLayout: View {
    @ScaledMetric(relativeTo: .callout) private var ringDiameter: CGFloat = 42
    let panels: [ProviderPanel]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(panels.enumerated()), id: \.element.id) { index, panel in
                if index > 0 { Divider() }
                VStack(alignment: .leading, spacing: 7) {
                    ProviderHeader(panel: panel,
                                   font: .system(.footnote, design: .rounded).weight(.bold))
                    if let error = panel.error {
                        PanelError(message: error)
                    } else {
                        ForEach(Array(panel.windows.enumerated()), id: \.offset) { _, window in
                            HStack(alignment: .center, spacing: 10) {
                                RingGauge(remaining: window.displayRemainingPercent,
                                          diameter: ringDiameter)
                                VStack(alignment: .leading, spacing: 2) {
                                    WindowHeadline(window: window,
                                                   labelFont: .system(.caption, design: .rounded).weight(.medium))
                                    Text(panel.caption(for: window))
                                        .font(.rowCaption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(panel.spoken)
            }
        }
        .padding(12)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

// MARK: - TERMINAL

/// Console surface, monospaced block bars. Everything aligns on a character grid,
/// which is why the window label gets a fixed-width column.
struct TerminalLayout: View {
    @ScaledMetric(relativeTo: .caption) private var labelWidth: CGFloat = 74
    let panels: [ProviderPanel]

    private let ink = Color(red: 0.62, green: 0.94, blue: 0.68)

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("ration --limits")
                    .font(.consoleBody)
                    .foregroundStyle(ink.opacity(0.85))
                Spacer()
                Text("TERMINAL")
                    .font(.system(.caption2, design: .monospaced).weight(.bold))
                    .foregroundStyle(.white.opacity(0.45))
            }

            ForEach(panels) { panel in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("> \(panel.provider.shortName.lowercased())")
                            .font(.system(.caption, design: .monospaced).weight(.bold))
                            .foregroundStyle(ink)
                        Spacer(minLength: 6)
                        if let note = panel.note {
                            Text(note)
                                .font(.system(.caption2, design: .monospaced))
                                .foregroundStyle(.white.opacity(0.6))
                        }
                    }

                    if let error = panel.error {
                        Text("  ! \(error)")
                            .font(.consoleBody)
                            .foregroundStyle(.white.opacity(0.72))
                    } else {
                        ForEach(Array(panel.windows.enumerated()), id: \.offset) { _, window in
                            let remaining = window.displayRemainingPercent
                            let pressure = remaining.map(Pressure.init) ?? .caution
                            let bar = blockBar(remaining: remaining)
                            VStack(alignment: .leading, spacing: 1) {
                                HStack(spacing: 7) {
                                    Text(window.label)
                                        .font(.consoleBody)
                                        .foregroundStyle(.white.opacity(0.9))
                                        .frame(width: labelWidth, alignment: .leading)
                                    // Empty cells stay neutral; only the filled
                                    // cells carry the pressure colour. Two views
                                    // rather than concatenated Text runs, because
                                    // Text.foregroundStyle is macOS 14+ and the
                                    // deprecated alternative would fail CI's
                                    // warnings-as-errors build.
                                    HStack(spacing: 0) {
                                        Text(bar.empty)
                                            .foregroundStyle(.white.opacity(0.22))
                                        Text(bar.filled)
                                            .foregroundStyle(pressureOnDark(pressure))
                                    }
                                    .font(.consoleBar)
                                    if let remaining {
                                        Text(fmtPercent(remaining))
                                            .font(.consoleBar)
                                            .foregroundStyle(.white)
                                        Text(pressure.word)
                                            .font(.system(.caption2, design: .monospaced).weight(.semibold))
                                            .foregroundStyle(pressureOnDark(pressure))
                                    } else {
                                        Text("—")
                                            .font(.consoleBar)
                                            .foregroundStyle(.white)
                                        Text("확인 대기")
                                            .font(.system(.caption2, design: .monospaced).weight(.semibold))
                                            .foregroundStyle(.white.opacity(0.6))
                                    }
                                }
                                // A caption indented to the bar column had no
                                // room left and wrapped onto a second line.
                                Text(panel.caption(for: window))
                                    .font(.system(.caption2, design: .monospaced))
                                    .foregroundStyle(.white.opacity(0.6))
                                    .padding(.leading, 14)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(panel.spoken)
            }
        }
        .padding(13)
        .background(Color(red: 0.06, green: 0.07, blue: 0.08),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(ink.opacity(0.28), lineWidth: 1)
        }
    }
}

// MARK: - TIDE

/// Vertical reservoirs, one per window, with the detail lines as a legend below.
/// The columns give the comparison at a glance; the legend keeps the reset times
/// readable instead of squeezing them under a narrow column.
struct TideLayout: View {
    @ScaledMetric(relativeTo: .callout) private var columnHeight: CGFloat = 58
    let panels: [ProviderPanel]

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            ForEach(Array(panels.enumerated()), id: \.element.id) { index, panel in
                if index > 0 { Divider() }
                VStack(alignment: .leading, spacing: 8) {
                    ProviderHeader(panel: panel)

                    if let error = panel.error {
                        PanelError(message: error)
                    } else {
                        // Legend beside the columns, not beneath them. A provider
                        // with one window (Codex today) left the right half of the
                        // card empty and pushed the popover needlessly tall.
                        HStack(alignment: .bottom, spacing: 12) {
                            ForEach(Array(panel.windows.enumerated()), id: \.offset) { _, window in
                                VStack(spacing: 4) {
                                    Text(window.displayRemainingPercent.map(fmtPercent) ?? "—")
                                        .font(.rowValue)
                                    ColumnGauge(remaining: window.displayRemainingPercent,
                                                height: columnHeight)
                                    Text(window.label.replacingOccurrences(of: " 한도", with: ""))
                                        .font(.system(.caption2, design: .rounded).weight(.semibold))
                                }
                            }

                            VStack(alignment: .leading, spacing: 5) {
                                ForEach(Array(panel.windows.enumerated()), id: \.offset) { _, window in
                                    VStack(alignment: .leading, spacing: 1) {
                                        HStack(spacing: 5) {
                                            Text(window.label)
                                                .font(.rowLabel)
                                            if let remaining = window.displayRemainingPercent {
                                                let pressure = Pressure(remaining: remaining)
                                                Text(pressure.word)
                                                    .font(.rowState)
                                                    .foregroundStyle(Color(nsColor: pressure.textColor))
                                            } else {
                                                Text("확인 대기")
                                                    .font(.rowState)
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                        Text(panel.resetCaption(for: window))
                                            .font(.rowCaption)
                                            .foregroundStyle(.secondary)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                            }
                            .padding(.bottom, 2)

                            Spacer(minLength: 0)
                        }
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(panel.spoken)
            }
        }
        .padding(12)
        .background(
            LinearGradient(colors: [Color.accentColor.opacity(0.10), Color.accentColor.opacity(0.03)],
                           startPoint: .top, endPoint: .bottom),
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
    }
}

// MARK: - Absent providers

/// Shown when nothing is visible, which happens if someone hides both providers
/// or runs the app on a machine with neither tool installed. An empty popover
/// with no explanation would look broken.
struct NoProvidersNotice: View {
    @EnvironmentObject private var store: UsageStore

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("표시할 공급자가 없습니다")
                .font(.panelName)
            Text("Codex 또는 Claude Code를 한 번 사용하면 자동으로 나타납니다. 아래 메뉴에서 직접 표시할 수도 있습니다.")
                .font(.rowCaption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// One quiet line naming what is being kept off screen, with a way back.
///
/// Auto-hiding without saying so is how a user concludes the app is broken. This
/// says what was hidden and why, in one line, and nothing at all when both
/// providers are on screen.
struct SuppressedProvidersBar: View {
    @EnvironmentObject private var store: UsageStore

    var body: some View {
        let suppressed = store.suppressedProviders
        if !suppressed.isEmpty {
            // Reads "숨김: Claude  표시". Naming the provider twice in a row
            // ("Claude 숨김  Claude 표시") was just noise.
            HStack(spacing: 6) {
                Image(systemName: "eye.slash")
                    .imageScale(.small)
                Text("숨김: " + suppressed.map(\.shortName).joined(separator: ", "))
                ForEach(suppressed, id: \.self) { provider in
                    Button(suppressed.count > 1 ? "\(provider.shortName) 표시" : "표시") {
                        store.setVisibility(provider, .shown)
                    }
                    .buttonStyle(.link)
                }
                Spacer(minLength: 0)
            }
            .font(.fineprint)
            .foregroundStyle(.secondary)
        }
    }
}

// MARK: - Login item

struct LoginItemToggle: View {
    @EnvironmentObject private var store: UsageStore

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Toggle("로그인 시 자동 실행", isOn: Binding(
                get: { store.launchesAtLogin },
                set: { store.launchesAtLogin = $0 }
            ))
            .toggleStyle(.checkbox)
            .font(.controlLabel)
            .disabled(isUnavailable)

            if let message = store.loginItemState.message {
                HStack(spacing: 6) {
                    Text(message)
                        .font(.fineprint)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if case .requiresApproval = store.loginItemState,
                       let url = LoginItem.settingsURL {
                        Button("열기") { NSWorkspace.shared.open(url) }
                            .buttonStyle(.link)
                            .font(.fineprint)
                    }
                }
            }
        }
    }

    private var isUnavailable: Bool {
        if case .unavailable = store.loginItemState { return true }
        return false
    }
}

// MARK: - Provider menus

struct ProviderMenus: View {
    var body: some View {
        HStack(spacing: 10) {
            ForEach(Provider.allCases, id: \.self) { provider in
                ProviderMenu(provider: provider)
            }
            Spacer()
        }
    }
}

/// Plan label and visibility for one provider, in one menu. Two separate rows of
/// menus would take a third of the popover's width for settings that are touched
/// once.
struct ProviderMenu: View {
    @EnvironmentObject private var store: UsageStore
    let provider: Provider

    var body: some View {
        Menu(provider.shortName) {
            let plan = Settings.plan(provider).storedValue
            let detected = store.usage(for: provider).detectedPlan

            Section("플랜") {
                PlanOption(title: detected.map { "자동 감지 (\($0))" } ?? "자동 감지 (감지 불가)",
                           value: "", selected: plan)
                ForEach(Settings.planOptions[provider] ?? [], id: \.self) { option in
                    PlanOption(title: option, value: option, selected: plan)
                }
                PlanOption(title: "표시 안 함", value: "none", selected: plan)
            }

            Section("섹션 표시") {
                let current = store.visibility(for: provider)
                ForEach(ProviderVisibility.allCases, id: \.self) { option in
                    Button {
                        store.setVisibility(provider, option)
                    } label: {
                        HStack {
                            Text(option == .auto ? autoLabel : option.label)
                            if option == current { Image(systemName: "checkmark") }
                        }
                    }
                }
            }
        }
        .menuStyle(.borderlessButton)
        .font(.controlLabel)
        .fixedSize()
    }

    /// Spells out what auto currently resolves to, so the setting is not a guess.
    private var autoLabel: String {
        store.usage(for: provider).sourceExists
            ? "자동 (사용 기록 있음 · 표시 중)"
            : "자동 (사용 기록 없음 · 숨김)"
    }

    @ViewBuilder
    private func PlanOption(title: String, value: String, selected: String) -> some View {
        Button {
            store.setPlan(provider, stored: value)
        } label: {
            HStack {
                Text(title)
                if value == selected { Image(systemName: "checkmark") }
            }
        }
    }
}

// MARK: - Channels

struct TelegramPanel: View {
    @EnvironmentObject private var store: UsageStore
    @State private var expanded = false

    var body: some View {
        DisclosureGroup("Telegram 알림", isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 7) {
                SecureField("BotFather 토큰", text: $store.telegramTokenDraft)
                    .textFieldStyle(.roundedBorder)
                HStack {
                    Button("연결", action: store.connectTelegram)
                        .disabled(store.telegramTokenDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    Button("테스트", action: store.testTelegram)
                        .disabled(!store.telegramConnected)
                    Button("해제", action: store.disconnectTelegram)
                        .disabled(!store.telegramConnected)
                    Toggle("한도 알림", isOn: $store.telegramEnabled)
                        .toggleStyle(.checkbox)
                        .disabled(!store.telegramConnected)
                }
                Text(store.telegramStatus)
                    .font(.fineprint)
                    .foregroundStyle(.secondary)
                Text("토큰은 Keychain에만 저장됩니다. 위젯을 종료하면 텔레그램 예약 발송은 동작하지 않습니다.")
                    .font(.fineprint)
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 6)
        }
        .font(.controlLabel)
    }
}

struct EmailPanel: View {
    @EnvironmentObject private var store: UsageStore
    @State private var expanded = false

    var body: some View {
        DisclosureGroup("이메일 알림", isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 7) {
                TextField("받는 이메일", text: $store.emailRecipient)
                    .textFieldStyle(.roundedBorder)
                HStack {
                    Button("테스트", action: store.testEmail)
                        .disabled(!isPlausibleEmail(store.emailRecipient))
                    Toggle("한도 알림", isOn: $store.emailEnabled)
                        .toggleStyle(.checkbox)
                        .disabled(!isPlausibleEmail(store.emailRecipient))
                }
                Text(store.emailStatus)
                    .font(.fineprint)
                    .foregroundStyle(.secondary)
                Text("macOS Mail에 발신 계정이 설정되어 있어야 합니다. 첫 전송 때 Mail 자동화 권한을 허용하세요.")
                    .font(.fineprint)
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 6)
        }
        .font(.controlLabel)
    }
}

// MARK: - Settings window

struct SettingsView: View {
    @EnvironmentObject private var store: UsageStore

    var body: some View {
        Form {
            Picker("메뉴바 표시", selection: $store.source) {
                ForEach(IconSource.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            Picker("스킨", selection: $store.theme) {
                ForEach(WidgetTheme.allCases, id: \.self) { theme in
                    Text("\(theme.label) — \(theme.summary)").tag(theme)
                }
            }
            Section("공급자 표시") {
                ForEach(Provider.allCases, id: \.self) { provider in
                    Picker(provider.title, selection: Binding(
                        get: { store.visibility(for: provider) },
                        set: { store.setVisibility(provider, $0) }
                    )) {
                        ForEach(ProviderVisibility.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    if !store.usage(for: provider).sourceExists {
                        Text("이 Mac에 \(provider.shortName) 사용 기록이 없습니다.")
                            .font(.fineprint)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Toggle("한도 알림", isOn: $store.localAlertsEnabled)
                .toggleStyle(.checkbox)
            if let status = store.localAlertStatus {
                Text(status)
                    .font(.fineprint)
                    .foregroundStyle(.secondary)
            }
            LoginItemToggle()
            Section("한도 알림") {
                if store.scheduledEvents.isEmpty {
                    Text("예정된 한도 알림이 없습니다.")
                    .foregroundStyle(.secondary)
                } else {
                    ForEach(store.scheduledEvents) { event in
                        LabeledContent(event.title) {
                            Text(event.kind == .exhausted
                                 ? "지금"
                                 : (fmtReset(event.resetsAt, estimate: event.isEstimate) ?? "—"))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .padding()
        .frame(minWidth: 380)
    }
}
