// Ration — menu bar view of Claude Code and Codex subscription quota.
//
// A ration is a fixed allowance for a fixed period, which is exactly what a
// 5-hour or weekly usage window is. All parsing, validation and alert scheduling
// lives in RationCore so it can be tested without launching an app. This target
// is the SwiftUI shell only.
import AppKit
import SwiftUI
import RationCore

@main
struct RationApp: App {
    @StateObject private var store = UsageStore()



    var body: some Scene {
        MenuBarExtra {
            UsagePopover()
                .environmentObject(store)
        } label: {
            MenuBarLabel(remaining: store.tracked.remaining,
                         provider: store.tracked.provider,
                         source: store.source,
                         awaitingResetConfirmation: store.tracked.awaitingResetConfirmation,
                         // With one provider on screen the badge is noise: there
                         // is nothing to disambiguate, and the menu bar is the
                         // most expensive real estate on the machine.
                         showBadge: store.visibleProviders.count > 1)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
                .environmentObject(store)
        }
    }
}

/// Owns the snapshots, the refresh cadence and the alert wiring.
@MainActor
final class UsageStore: ObservableObject {
    /// A stat-only poll is cheap; the sources short-circuit when the underlying
    /// file has not changed, so this no longer re-reads gigabytes of session
    /// history on a timer.
    static let pollInterval: TimeInterval = 15

    @Published private(set) var codex = ProviderUsage(provider: .codex)
    @Published private(set) var claude = ProviderUsage(provider: .claude)
    @Published private(set) var isRefreshing = false

    @Published var source = Settings.iconSource {
        didSet { Settings.iconSource = source }
    }
    @Published var theme = Settings.theme {
        didSet { Settings.theme = theme }
    }
    @Published var localAlertsEnabled = Settings.localAlertsEnabled {
        didSet {
            Settings.localAlertsEnabled = localAlertsEnabled
            if localAlertsEnabled {
                Task { await AlertCenter.shared.requestLocalAuthorization(); syncAlerts() }
            } else {
                syncAlerts()
            }
        }
    }
    @Published private(set) var localAlertStatus: String?

    /// Mirrors the system's login-item state. Not a stored preference: the user
    /// can revoke it in System Settings and we would never be told.
    @Published private(set) var loginItemState = LoginItem.state
    var launchesAtLogin: Bool {
        get { loginItemState.isOn }
        set { loginItemState = LoginItem.set(newValue) }
    }

    @Published var telegramTokenDraft = ""
    @Published var telegramStatus = Settings.telegramChatID == nil ? "연결 안 됨" : "연결됨"
    @Published var telegramConnected = Settings.telegramChatID != nil
    @Published var telegramEnabled = Settings.telegramAlertsEnabled {
        didSet { Settings.telegramAlertsEnabled = telegramEnabled; syncAlerts() }
    }

    @Published var emailRecipient = Settings.emailRecipient {
        didSet { Settings.emailRecipient = emailRecipient }
    }
    @Published var emailStatus = Settings.emailRecipient.isEmpty ? "받는 주소 없음" : "설정됨"
    @Published var emailEnabled = Settings.emailAlertsEnabled {
        didSet {
            Settings.emailAlertsEnabled = emailEnabled
            if emailEnabled, !isPlausibleEmail(emailRecipient) {
                emailStatus = "받는 이메일 주소를 확인하세요"
            }
            syncAlerts()
        }
    }

    private let codexSource = CodexSource()
    private let claudeSource = ClaudeSource()
    private var codexFingerprint: CodexSource.Fingerprint?
    private var claudeFingerprint: ClaudeSource.Fingerprint?
    private var timer: Timer?
    private var refreshTask: Task<Void, Never>?
    private var observers: [NSObjectProtocol] = []

    init() {
        AlertCenter.shared.onStatus = { [weak self] channel, message in
            self?.apply(status: message, for: channel)
        }
        refresh(force: true)
        let refreshTimer = Timer(timeInterval: Self.pollInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        RunLoop.main.add(refreshTimer, forMode: .common)
        timer = refreshTimer
        observeSystemEvents()
        Task { await AlertCenter.shared.refreshAuthorizationStatus() }
    }

    /// Re-reads the login-item state. Called when the popover opens, because
    /// approval happens outside the app and can be revoked there too.
    func refreshLoginItemState() {
        loginItemState = LoginItem.state
    }

    /// Waking from sleep and moving the clock both invalidate every countdown we
    /// hold, so both force a full re-read and re-arm.
    private func observeSystemEvents() {
        let workspace = NSWorkspace.shared.notificationCenter
        observers.append(workspace.addObserver(forName: NSWorkspace.didWakeNotification,
                                              object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.refresh(force: true) }
        })
        observers.append(NotificationCenter.default.addObserver(
            forName: NSNotification.Name.NSSystemClockDidChange,
            object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.refresh(force: true) }
        })
        observers.append(NotificationCenter.default.addObserver(
            forName: NSNotification.Name.NSSystemTimeZoneDidChange,
            object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.refresh(force: true) }
        })
    }

    // MARK: Menu bar target

    /// Which provider the icon is speaking for, and how much it has left.
    /// In `.auto` the provider is reported too — the old build showed a bare
    /// number with no way to tell whose quota it was.
    ///
    /// A hidden provider is never tracked. Pointing the menu bar at a provider
    /// you have hidden would show a permanent em dash with no visible cause.
    var tracked: (provider: Provider?, remaining: Double?, awaitingResetConfirmation: Bool) {
        let visible = visibleProviders
        if let pinned = source.provider, visible.contains(pinned) {
            let usage = usage(for: pinned)
            return (pinned,
                    usage.remainingPercent,
                    usage.windows.contains { $0.awaitingResetConfirmation })
        }

        // Unknown because an estimated reset is awaiting confirmation is more
        // urgent than any known percentage. Dropping nil candidates here would
        // make auto mode switch to a healthy provider and conceal the rollover.
        if let pending = visible.first(where: { provider in
            usage(for: provider).windows.contains { $0.awaitingResetConfirmation }
        }) {
            return (pending, nil, true)
        }

        let candidates: [(Provider, Double)] = visible.compactMap { provider in
            usage(for: provider).remainingPercent.map { (provider, $0) }
        }
        guard let tightest = candidates.min(by: { $0.1 < $1.1 }) else {
            return (nil, nil, false)
        }
        return (tightest.0, tightest.1, false)
    }

    func usage(for provider: Provider) -> ProviderUsage {
        provider == .codex ? codex : claude
    }

    // MARK: Visibility

    /// Bumped whenever visibility changes, to republish the views.
    @Published private(set) var visibilityRevision = 0

    func visibility(for provider: Provider) -> ProviderVisibility {
        Settings.visibility(provider)
    }

    func setVisibility(_ provider: Provider, _ visibility: ProviderVisibility) {
        Settings.setVisibility(provider, visibility)
        visibilityRevision += 1
    }

    /// Providers whose section should be rendered.
    var visibleProviders: [Provider] {
        Provider.allCases.filter {
            Settings.visibility($0).isVisible(sourceExists: usage(for: $0).sourceExists)
        }
    }

    /// Providers being kept out of sight, so the UI can offer to bring them back
    /// instead of hiding the option along with the section.
    var suppressedProviders: [Provider] {
        Provider.allCases.filter { !visibleProviders.contains($0) }
    }

    func plan(for provider: Provider) -> String? {
        Settings.plan(provider).resolve(detected: usage(for: provider).detectedPlan)
    }

    func setPlan(_ provider: Provider, stored: String) {
        Settings.setPlan(provider, PlanChoice(stored: stored))
        objectWillChange.send()
    }

    // MARK: Refresh

    /// - Parameter force: ignore the mtime cache. Used for manual refresh and
    ///   after events that invalidate our timers.
    func refresh(force: Bool = false) {
        // Overlapping reads used to be possible whenever a read outran the
        // timer; the second one would clobber the first's fingerprints.
        guard refreshTask == nil else { return }
        isRefreshing = true

        let now = Date()
        let codexSource = self.codexSource
        let claudeSource = self.claudeSource
        let codexPrint = force ? nil : codexFingerprint
        let claudePrint = force ? nil : claudeFingerprint

        refreshTask = Task { [weak self] in
            async let codexRead = Task.detached(priority: .utility) {
                codexSource.read(now: now, unchangedSince: codexPrint)
            }.value
            async let claudeRead = Task.detached(priority: .utility) {
                claudeSource.read(now: now, unchangedSince: claudePrint)
            }.value
            let (codexResult, claudeResult) = await (codexRead, claudeRead)

            guard let self else { return }
            if let codexResult {
                self.codex = codexResult.usage
                self.codexFingerprint = codexResult.fingerprint
            }
            if let claudeResult {
                self.claude = claudeResult.usage.reconcilingElapsedEstimatedResets(now: now)
                self.claudeFingerprint = claudeResult.fingerprint
            } else {
                // The file may be byte-for-byte unchanged while an estimated
                // reset boundary passes. Reconcile on every refresh so a
                // stale pre-reset 0% becomes confirmation-pending on time.
                self.claude = self.claude.reconcilingElapsedEstimatedResets(now: now)
            }
            self.isRefreshing = false
            self.refreshTask = nil
            self.syncAlerts()
        }
    }

    // MARK: Alerts

    private func syncAlerts() {
        // Hidden means out of sight and out of earshot. Alerting about a provider
        // whose section you removed would be unexplainable from the UI.
        let events = AlertEvent.events(from: visibleProviders.map { usage(for: $0) })
        AlertCenter.shared.update(events: events, config: .init(
            localEnabled: localAlertsEnabled,
            telegramEnabled: telegramEnabled,
            emailEnabled: emailEnabled,
            emailRecipient: emailRecipient
        ))
        if localAlertsEnabled, AlertCenter.shared.localAuthorizationDenied {
            localAlertStatus = "알림 권한이 거부되어 있습니다. 시스템 설정에서 허용하세요."
        } else {
            localAlertStatus = nil
        }
    }

    private func apply(status: String, for channel: AlertChannel) {
        switch channel {
        case .local:    localAlertStatus = status
        case .telegram: telegramStatus = status
        case .email:    emailStatus = status
        }
    }

    /// Windows the widget is currently watching, nearest deadline first.
    var scheduledEvents: [AlertEvent] {
        AlertEvent.events(from: visibleProviders.map { usage(for: $0) })
    }

    /// Menu bar choices that can actually be honoured right now.
    var selectableSources: [IconSource] {
        let visible = visibleProviders
        return IconSource.allCases.filter { source in
            guard let provider = source.provider else { return visible.count > 1 }
            return visible.contains(provider)
        }
    }

    // MARK: Channel actions

    func connectTelegram() {
        let token = telegramTokenDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { telegramStatus = "토큰을 입력하세요"; return }
        telegramStatus = "연결 확인 중…"
        Task { [weak self] in
            do {
                let connection = try await TelegramBot.connect(token: token)
                try TelegramSettingsStore.save(token: token)
                Settings.telegramChatID = connection.chatID
                guard let self else { return }
                self.telegramTokenDraft = ""
                self.telegramConnected = true
                self.telegramEnabled = true
                self.telegramStatus = "@\(connection.botName) 연결됨"
            } catch {
                self?.telegramStatus = error.localizedDescription
            }
        }
    }

    func disconnectTelegram() {
        TelegramSettingsStore.clear()
        Settings.telegramChatID = nil
        telegramConnected = false
        telegramEnabled = false
        telegramStatus = "연결 안 됨"
    }

    func testTelegram() {
        guard let token = TelegramSettingsStore.token(), let chatID = Settings.telegramChatID else {
            telegramStatus = "먼저 봇을 연결하세요"; return
        }
        telegramStatus = "테스트 전송 중…"
        Task { [weak self] in
            do {
                try await TelegramBot.send(token: token, chatID: chatID,
                                           text: "✅ Ration 연결 테스트")
                self?.telegramStatus = "테스트 메시지 전송됨"
            } catch {
                self?.telegramStatus = error.localizedDescription
            }
        }
    }

    func testEmail() {
        let recipient = emailRecipient.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isPlausibleEmail(recipient) else {
            emailStatus = "받는 이메일 주소를 확인하세요"; return
        }
        Settings.emailRecipient = recipient
        emailStatus = "테스트 전송 중…"
        Task { [weak self] in
            do {
                try await MailSender.send(to: recipient,
                                          subject: "Ration 테스트",
                                          body: "이메일 알림 연결 테스트입니다.")
                self?.emailStatus = "테스트 이메일 전송됨"
            } catch {
                self?.emailStatus = error.localizedDescription
            }
        }
    }
}
