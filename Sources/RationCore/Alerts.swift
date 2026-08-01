import Foundation
import UserNotifications

public enum AlertKind: String, Sendable, Hashable {
    case reset
    case exhausted
}

/// One quota alert, addressed by a stable identity.
///
/// `id` includes the reset instant, which is what makes duplicate suppression
/// possible: the same rollover keeps the same id no matter how many times the
/// snapshot is re-read, while a genuinely new rollover gets a new one.
public struct AlertEvent: Sendable, Hashable, Identifiable {
    public let provider: Provider
    public let windowKey: String
    public let label: String
    public let resetsAt: Date
    public let isEstimate: Bool
    public let kind: AlertKind
    /// When this event should be delivered. Exhaustion is immediate; reset is
    /// delivered at the provider's reset time.
    public let dueAt: Date

    public init(provider: Provider, windowKey: String, label: String, resetsAt: Date,
                isEstimate: Bool, kind: AlertKind = .reset, dueAt: Date? = nil) {
        self.provider = provider
        self.windowKey = windowKey
        self.label = label
        self.resetsAt = resetsAt
        self.isEstimate = isEstimate
        self.kind = kind
        self.dueAt = dueAt ?? resetsAt
    }

    public var id: String {
        switch kind {
        case .reset:
            // Keep the pre-exhaustion format so existing delivered ledgers do
            // not send the same reset again after an app update.
            return "\(provider.rawValue).\(windowKey).\(Int(resetsAt.timeIntervalSince1970))"
        case .exhausted:
            return "\(provider.rawValue).exhausted.\(windowKey).\(Int(resetsAt.timeIntervalSince1970))"
        }
    }

    public var title: String {
        switch kind {
        case .reset:
            return isEstimate
                ? "\(provider.shortName) \(label) 예상 초기화 시각 도달"
                : "\(provider.shortName) \(label) 초기화"
        case .exhausted:
            return "\(provider.shortName) \(label) 사용량 소진"
        }
    }
    public var body: String {
        switch kind {
        case .reset:
            return isEstimate
                ? "추정한 초기화 시각이 지났습니다. 실제 사용 가능량은 사용률 하락이 기록될 때 확인됩니다."
                : "사용 가능량이 새로 열렸습니다."
        case .exhausted:
            return "사용 가능량이 0%입니다."
        }
    }

    /// Windows closer than this are not worth a scheduled alert.
    public static let minimumLeadTime: TimeInterval = 60

    /// Builds the alert set from snapshots. Pure, so duplicate-suppression and
/// window-selection rules are testable without a notification centre.
    public static func events(from usages: [ProviderUsage], now: Date = Date()) -> [AlertEvent] {
        var seen = Set<String>()
        var events: [AlertEvent] = []
        for usage in usages {
            for window in usage.windows {
                // Schedulable == the provider told us the window length. Matching
                // on the display label instead is how alerts used to disappear
                // whenever a provider renamed or resized a window.
                guard window.kind.isSchedulable, let reset = window.resetsAt else { continue }
                if reset.timeIntervalSince(now) > minimumLeadTime {
                    let event = AlertEvent(provider: usage.provider,
                                           windowKey: window.kind.alertKey,
                                           label: window.label,
                                           resetsAt: reset,
                                           isEstimate: window.resetIsEstimate)
                    if seen.insert(event.id).inserted { events.append(event) }
                }
                // An expired Claude estimate is intentionally nil in the display
                // model, so it cannot create a false "0%" alert while waiting for
                // the provider to confirm the rollover.
                if !usage.isStale(now: now), window.displayRemainingPercent == 0 {
                    let event = AlertEvent(provider: usage.provider,
                                           windowKey: window.kind.alertKey,
                                           label: window.label,
                                           resetsAt: reset,
                                           isEstimate: window.resetIsEstimate,
                                           kind: .exhausted,
                                           dueAt: now)
                    if seen.insert(event.id).inserted { events.append(event) }
                }
            }
        }
        return events.sorted { $0.dueAt < $1.dueAt }
    }
}

public enum AlertChannel: String, Sendable, CaseIterable {
    case local, telegram, email
}

/// Single owner of every reset alert, for every channel.
///
/// There used to be three near-identical copies of this loop (local
/// notifications, Telegram, email), each matching windows by Korean label and
/// each cancelling and re-arming every timer on every 30-second refresh. One
/// owner, one selection rule, one ledger.
@MainActor
public final class AlertCenter {
    public struct Config: Sendable {
        public var localEnabled: Bool
        public var telegramEnabled: Bool
        public var emailEnabled: Bool
        public var emailRecipient: String

        public init(localEnabled: Bool, telegramEnabled: Bool, emailEnabled: Bool, emailRecipient: String) {
            self.localEnabled = localEnabled
            self.telegramEnabled = telegramEnabled
            self.emailEnabled = emailEnabled
            self.emailRecipient = emailRecipient
        }
    }

    public static let shared = AlertCenter()

    /// Retry schedule for out-of-process channels.
    static let backoff: [TimeInterval] = [0, 4, 20]

    public private(set) var localAuthorizationDenied = false
    /// Last delivery problem worth surfacing, per channel.
    public var onStatus: (@MainActor (AlertChannel, String) -> Void)?

    private var timers: [String: Task<Void, Never>] = [:]
    private var delivered: Set<String>

    private init() {
        delivered = Set(Settings.sentAlertIDs)
    }

    /// UNUserNotificationCenter traps when the process has no bundle identity,
    /// which is exactly the case under `swift run`.
    private var notificationsAvailable: Bool { Bundle.main.bundleIdentifier != nil }

    // MARK: Authorization

    /// Asks once, then reports the real answer. The previous version discarded
    /// the result, so a denied prompt left the toggle switched on and the user
    /// believing alerts were armed.
    public func requestLocalAuthorization() async {
        guard notificationsAvailable else {
            localAuthorizationDenied = true
            onStatus?(.local, "알림은 앱 번들로 실행할 때만 동작합니다.")
            return
        }
        let center = UNUserNotificationCenter.current()
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        let settings = await center.notificationSettings()
        localAuthorizationDenied = !granted && settings.authorizationStatus != .authorized
        if localAuthorizationDenied {
            onStatus?(.local, "시스템 설정에서 알림 권한을 허용해야 합니다.")
        }
    }

    public func refreshAuthorizationStatus() async {
        guard notificationsAvailable else { return }
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        localAuthorizationDenied = settings.authorizationStatus == .denied
    }

    // MARK: Scheduling

    public func update(events: [AlertEvent], config: Config) {
        syncLocalNotifications(events: events, enabled: config.localEnabled)

        // Credentials are checked here but read again at fire time, so revoking a
        // bot or clearing a recipient cannot be resurrected by a stale capture.
        let telegramReady = config.telegramEnabled
            && TelegramSettingsStore.token() != nil
            && Settings.telegramChatID != nil
        let emailReady = config.emailEnabled && isPlausibleEmail(config.emailRecipient)

        var wanted: [String: (AlertEvent, AlertChannel)] = [:]
        for event in events {
            for channel in [AlertChannel.telegram, .email] {
                let ready = channel == .telegram ? telegramReady : emailReady
                guard ready, !delivered.contains(ledgerKey(event, channel)) else { continue }
                wanted[timerKey(event, channel)] = (event, channel)
            }
        }

        // Re-arm only what is new. Rebuilding every timer on every refresh reset
        // each countdown and made delivery timing depend on refresh cadence.
        for (key, task) in timers where wanted[key] == nil {
            task.cancel()
            timers.removeValue(forKey: key)
        }
        for (key, entry) in wanted where timers[key] == nil {
            let (event, channel) = entry
            timers[key] = makeTimer(event: event, channel: channel, config: config)
        }
    }

    public func cancelAll() {
        timers.values.forEach { $0.cancel() }
        timers.removeAll()
        guard notificationsAvailable else { return }
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
    }

    private func timerKey(_ event: AlertEvent, _ channel: AlertChannel) -> String {
        "\(channel.rawValue)|\(event.id)"
    }

    private func ledgerKey(_ event: AlertEvent, _ channel: AlertChannel) -> String {
        timerKey(event, channel)
    }

    private func makeTimer(event: AlertEvent, channel: AlertChannel, config: Config) -> Task<Void, Never> {
        let recipient = config.emailRecipient.trimmingCharacters(in: .whitespacesAndNewlines)
        return Task { @MainActor [weak self] in
            let delay = event.dueAt.timeIntervalSinceNow
            if delay > 0 {
                do { try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000)) }
                catch { return }
            }
            guard !Task.isCancelled, let self else { return }
            await self.deliver(event: event, channel: channel, recipient: recipient)
        }
    }

    private func deliver(event: AlertEvent, channel: AlertChannel, recipient: String) async {
        let key = ledgerKey(event, channel)
        guard !delivered.contains(key) else { return }

        var lastError: String?
        for (attempt, wait) in Self.backoff.enumerated() {
            if wait > 0 {
                do { try await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)) }
                catch { return }
            }
            do {
                switch channel {
                case .telegram:
                    guard let token = TelegramSettingsStore.token(),
                          let chatID = Settings.telegramChatID else {
                        lastError = "봇 연결이 해제되었습니다."
                        break
                    }
                    try await TelegramBot.send(token: token, chatID: chatID,
                                               text: "🔔 \(event.title)\n\(event.body)")
                case .email:
                    try await MailSender.send(to: recipient, subject: event.title, body: event.body)
                case .local:
                    return  // local alerts go through UNUserNotificationCenter
                }
                markDelivered(key)
                onStatus?(channel, "\(event.title) 알림 전송됨")
                return
            } catch {
                lastError = error.localizedDescription
                _ = attempt
            }
        }
        onStatus?(channel, lastError ?? "알림 전송 실패")
    }

    private func markDelivered(_ key: String) {
        delivered.insert(key)
        var ledger = Settings.sentAlertIDs
        ledger.append(key)
        Settings.sentAlertIDs = ledger
        delivered = Set(Settings.sentAlertIDs)
    }

    /// Local notifications are declared, not incrementally patched: clear ours,
    /// then state the current set. Triggers are CALENDAR based, so re-declaring
    /// an unchanged reset produces a byte-identical request instead of a fresh
    /// countdown — the old interval triggers drifted a little every refresh.
    /// Already-delivered exhaustion notifications are not re-armed while the
    /// same reset cycle remains at 0%.
    private func syncLocalNotifications(events: [AlertEvent], enabled: Bool) {
        guard notificationsAvailable else { return }
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        guard enabled else { return }

        let calendar = Calendar.current
        for event in events {
            let dueNow = event.dueAt.timeIntervalSinceNow <= 0
            if dueNow {
                guard event.kind == .exhausted,
                      !delivered.contains(ledgerKey(event, .local)) else { continue }
                // Mark before scheduling so the 15-second refresh cannot keep
                // replacing the same one-second notification.
                markDelivered(ledgerKey(event, .local))
            }
            let content = UNMutableNotificationContent()
            content.title = event.title
            content.body = event.body
            content.sound = .default
            let trigger: UNNotificationTrigger
            if dueNow {
                trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
            } else {
                let components = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second],
                                                         from: event.dueAt)
                trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            }
            center.add(UNNotificationRequest(identifier: "local." + event.id,
                                             content: content,
                                             trigger: trigger),
                       withCompletionHandler: nil)
        }
    }
}
