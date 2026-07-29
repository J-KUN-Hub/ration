import AppKit
import SwiftUI
import RationCore

// MARK: - Shared vocabulary

/// Every size is expressed relative to a text style, so the whole widget follows
/// the system text size. Fixed 9-11pt fonts cannot be enlarged at all, which put
/// the old build out of reach for anyone using larger text.
extension Font {
    static let heroCaption = Font.system(.caption2, design: .rounded).weight(.bold)
    static let heroTitle = Font.system(.title3, design: .rounded).weight(.bold)
    static let heroValue = Font.system(.callout, design: .monospaced).weight(.bold)
    static let sectionTitle = Font.system(.callout).weight(.bold)
    static let sectionNote = Font.system(.caption2).weight(.medium)
    static let rowLabel = Font.system(.footnote).weight(.medium)
    static let rowState = Font.system(.caption2).weight(.semibold)
    static let rowValue = Font.system(.footnote, design: .monospaced).weight(.semibold)
    static let rowCaption = Font.system(.caption2)
    static let controlLabel = Font.system(.caption)
    static let fineprint = Font.system(.caption2)
}

/// "62% 남음" or "사용량 없음" — one phrasing for screen readers everywhere.
func spokenRemaining(_ remaining: Double?) -> String {
    remaining.map { fmtPercent($0) + " 남음" } ?? "사용량 없음"
}

func spokenProvider(_ provider: Provider, remaining: Double?) -> String {
    "\(provider.shortName) \(spokenRemaining(remaining))"
}

// MARK: - Menu bar

struct MenuBarLabel: View {
    /// The gauge is a rasterised NSImage whose outline uses labelColor. Reading
    /// colorScheme here is what makes SwiftUI rebuild it when the user switches
    /// appearance; without the dependency the stale bitmap stays on screen.
    @Environment(\.colorScheme) private var colorScheme
    let remaining: Double?
    let provider: Provider?
    let source: IconSource

    var body: some View {
        HStack(spacing: 4) {
            Image(nsImage: gaugeImage(remainingFraction: remaining.map { $0 / 100 }))
                .accessibilityHidden(true)
            Text(text)
                .font(.system(size: 11, weight: .medium, design: .monospaced))
        }
        .accessibilityLabel(accessibilityText)
    }

    /// Always names the provider, including in auto mode, so a single number is
    /// never ambiguous about whose quota it describes.
    private var text: String {
        guard let remaining else { return "—" }
        guard let provider else { return fmtPercent(remaining) }
        return "\(provider.badge) \(fmtPercent(remaining))"
    }

    private var accessibilityText: String {
        guard let provider else { return "\(source.label), \(spokenRemaining(remaining))" }
        return "\(source.label), \(spokenProvider(provider, remaining: remaining))"
    }
}

// MARK: - Popover

struct UsagePopover: View {
    @EnvironmentObject private var store: UsageStore

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ThemeHero(theme: store.theme,
                      codex: store.codex.remainingPercent,
                      claude: store.claude.remainingPercent)

            UsageSection(usage: store.codex, note: note(for: .codex))
            Divider()
            UsageSection(usage: store.claude, note: note(for: .claude))
            Divider()

            HStack(spacing: 10) {
                Picker("메뉴바", selection: $store.source) {
                    ForEach(IconSource.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .accessibilityLabel("메뉴바에 표시할 공급자")

                Picker("스킨", selection: $store.theme) {
                    ForEach(WidgetTheme.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .labelsHidden()
                .pickerStyle(.menu)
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

            PlanMenus()

            VStack(alignment: .leading, spacing: 4) {
                Toggle("한도 초기화 알림", isOn: $store.localAlertsEnabled)
                    .toggleStyle(.checkbox)
                    .font(.controlLabel)
                if let status = store.localAlertStatus {
                    Text(status)
                        .font(.fineprint)
                        .foregroundStyle(.secondary)
                }
            }

            TelegramPanel()
            EmailPanel()
        }
        .padding(14)
        .frame(minWidth: 320, idealWidth: 340, maxWidth: 420)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func note(for provider: Provider) -> String? {
        let usage = store.usage(for: provider)
        var parts: [String] = []
        if let plan = store.plan(for: provider) { parts.append(plan) }
        if usage.error == nil {
            parts.append(fmtAge(usage.sampledAt) + (usage.isStale() ? " · 오래됨" : ""))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

// MARK: - Sections

struct UsageSection: View {
    let usage: ProviderUsage
    let note: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(usage.provider.title)
                    .font(.sectionTitle)
                Spacer()
                if let note, !note.isEmpty {
                    Text(note)
                        .font(.sectionNote)
                        .foregroundStyle(.secondary)
                }
            }

            if let error = usage.error {
                Text(error)
                    .font(.rowLabel)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(usage.windows.enumerated()), id: \.offset) { _, window in
                    MeterRow(window: window)
                }
            }
        }
    }
}

struct MeterRow: View {
    let window: UsageWindow

    var body: some View {
        let remaining = window.remainingPercent
        let pressure = Pressure(remaining: remaining)
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                Text(window.label)
                    .font(.rowLabel)
                Spacer()
                Text(pressure.word)
                    .font(.rowState)
                    .foregroundStyle(Color(nsColor: pressure.textColor))
                Text("\(fmtPercent(remaining)) 남음")
                    .font(.rowValue)
            }

            GeometryReader { proxy in
                let fraction = max(0, min(remaining / 100, 1))
                let fill = fraction > 0 ? max(proxy.size.width * fraction, 7) : 0
                ZStack(alignment: .trailing) {
                    Capsule().fill(Color.primary.opacity(0.12))
                    Capsule()
                        .fill(Color(nsColor: pressure.fillColor))
                        .frame(width: fill)
                }
            }
            .frame(height: 7)

            Text(caption)
                .font(.rowCaption)
                .foregroundStyle(.secondary)
        }
        // One element per row. Previously the label, the state word, the value
        // and the bar were four separate elements repeating the same fact.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(window.label)
        .accessibilityValue("\(fmtPercent(remaining)) 남음, \(pressure.word), \(caption)")
    }

    private var caption: String {
        var value = "사용 \(fmtPercent(window.usedPercent))"
        if let reset = fmtReset(window.resetsAt, estimate: window.resetIsEstimate) {
            value += " · \(reset)"
        }
        return value
    }
}

// MARK: - Heroes

struct ThemeHero: View {
    let theme: WidgetTheme
    let codex: Double?
    let claude: Double?

    /// Themes are decoration; the numbers are the content. Every hero carries the
    /// same spoken summary so switching skins cannot hide data from VoiceOver.
    private var summary: String {
        "\(theme.label) 스킨, \(spokenProvider(.codex, remaining: codex)), \(spokenProvider(.claude, remaining: claude))"
    }

    var body: some View {
        Group {
            switch theme {
            case .original:  OriginalHero(codex: codex, claude: claude)
            case .reliquary: ReliquaryHero(codex: codex, claude: claude)
            case .halo:      HaloHero(codex: codex, claude: claude)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(summary)
    }
}

struct OriginalHero: View {
    let codex: Double?
    let claude: Double?

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("AI USAGE")
                    .font(.heroCaption)
                    .foregroundStyle(.secondary)
                Text("사용 가능량")
                    .font(.heroTitle)
            }
            Spacer()
            ProviderValue(name: Provider.codex.badge, remaining: codex)
            ProviderValue(name: Provider.claude.badge, remaining: claude)
        }
        .padding(12)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

struct ProviderValue: View {
    let name: String
    let remaining: Double?

    var body: some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text(name)
                .font(.heroCaption)
                .foregroundStyle(.secondary)
            Text(remaining.map(fmtPercent) ?? "—")
                .font(.heroValue)
        }
    }
}

struct ReliquaryHero: View {
    let codex: Double?
    let claude: Double?

    var body: some View {
        VStack(spacing: 8) {
            Text("RELIQUARY")
                .font(.system(.caption2, design: .serif).weight(.bold))
                .tracking(2)
                .foregroundStyle(Color(red: 0.92, green: 0.76, blue: 0.42))
            HStack {
                RelicOrb(name: "CODEX", remaining: codex,
                         color: Color(red: 0.04, green: 0.66, blue: 0.47))
                Spacer(minLength: 42)
                RelicOrb(name: "CLAUDE", remaining: claude,
                         color: Color(red: 0.86, green: 0.38, blue: 0.23))
            }
        }
        .padding(.horizontal, 32)
        .padding(.vertical, 12)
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

struct RelicOrb: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .footnote) private var diameter: CGFloat = 62
    let name: String
    let remaining: Double?
    let color: Color

    /// nil stays nil: an unknown quota must not be drawn as an empty vessel,
    /// which reads as "you are out".
    private var fraction: Double { min(max((remaining ?? 0) / 100, 0), 1) }

    var body: some View {
        VStack(spacing: 5) {
            ZStack {
                Circle()
                    .fill(Color.black.opacity(0.48))
                    .overlay {
                        GeometryReader { proxy in
                            VStack(spacing: 0) {
                                Spacer(minLength: 0)
                                LinearGradient(
                                    colors: [color.opacity(0.96), color.opacity(0.52)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                                .frame(height: proxy.size.height * (remaining == nil ? 0 : fraction))
                            }
                            .clipShape(Circle().inset(by: 4))
                        }
                    }
                    .overlay {
                        Circle()
                            .fill(
                                RadialGradient(
                                    colors: [.white.opacity(0.34), .clear],
                                    center: .init(x: 0.32, y: 0.22),
                                    startRadius: 1,
                                    endRadius: 24
                                )
                            )
                            .padding(4)
                            .allowsHitTesting(false)
                    }
                Circle()
                    .stroke(
                        AngularGradient(
                            colors: [Color(red: 0.98, green: 0.84, blue: 0.52),
                                     Color(red: 0.35, green: 0.20, blue: 0.08),
                                     Color(red: 0.94, green: 0.70, blue: 0.30),
                                     Color(red: 0.98, green: 0.84, blue: 0.52)],
                            center: .center
                        ),
                        lineWidth: 4
                    )
                Text(remaining.map(fmtPercent) ?? "—")
                    .font(.system(.footnote, design: .monospaced).weight(.bold))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.85), radius: 1, y: 1)
            }
            .frame(width: diameter, height: diameter)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.45), value: fraction)
            Text(name)
                .font(.heroCaption)
                .foregroundStyle(.white.opacity(0.76))
        }
    }
}

struct HaloHero: View {
    let codex: Double?
    let claude: Double?

    var body: some View {
        HStack(spacing: 34) {
            HaloRing(name: "CODEX", remaining: codex)
            HaloRing(name: "CLAUDE", remaining: claude)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 11)
        .background(.quaternary, in: Capsule())
    }
}

struct HaloRing: View {
    @ScaledMetric(relativeTo: .footnote) private var diameter: CGFloat = 54
    let name: String
    let remaining: Double?

    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                Circle().stroke(.primary.opacity(0.12), lineWidth: 5)
                if let remaining {
                    Circle()
                        .trim(from: 0, to: max(0.02, min(remaining / 100, 1)))
                        .stroke(Color(nsColor: Pressure(remaining: remaining).fillColor),
                                style: StrokeStyle(lineWidth: 5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                Text(remaining.map(fmtPercent) ?? "—")
                    .font(.system(.caption, design: .monospaced).weight(.bold))
            }
            .frame(width: diameter, height: diameter)
            Text(name)
                .font(.heroCaption)
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: - Plans

struct PlanMenus: View {
    @EnvironmentObject private var store: UsageStore

    var body: some View {
        HStack(spacing: 10) {
            PlanMenu(provider: .codex, title: "Codex")
            PlanMenu(provider: .claude, title: "Claude")
            Spacer()
        }
    }
}

struct PlanMenu: View {
    @EnvironmentObject private var store: UsageStore
    let provider: Provider
    let title: String

    var body: some View {
        Menu("\(title) 플랜") {
            let selected = Settings.plan(provider).storedValue
            let detected = store.usage(for: provider).detectedPlan
            PlanOption(title: detected.map { "자동 감지 (\($0))" } ?? "자동 감지 (감지 불가)",
                       value: "", selected: selected)
            Divider()
            ForEach(Settings.planOptions[provider] ?? [], id: \.self) { option in
                PlanOption(title: option, value: option, selected: selected)
            }
            Divider()
            PlanOption(title: "표시 안 함", value: "none", selected: selected)
        }
        .menuStyle(.borderlessButton)
        .font(.controlLabel)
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
                    Toggle("초기화 알림", isOn: $store.telegramEnabled)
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
                    Toggle("초기화 알림", isOn: $store.emailEnabled)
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
                ForEach(WidgetTheme.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            Toggle("한도 초기화 알림", isOn: $store.localAlertsEnabled)
                .toggleStyle(.checkbox)
            if let status = store.localAlertStatus {
                Text(status)
                    .font(.fineprint)
                    .foregroundStyle(.secondary)
            }
            Section("예약된 알림") {
                if store.scheduledEvents.isEmpty {
                    Text("예약된 초기화 알림이 없습니다.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(store.scheduledEvents) { event in
                        LabeledContent(event.title) {
                            Text(fmtReset(event.resetsAt, estimate: event.isEstimate) ?? "—")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .padding()
        .frame(minWidth: 360)
    }
}
