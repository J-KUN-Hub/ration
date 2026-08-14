import Foundation

/// Every persisted preference in one place, so nothing writes a bare string key
/// twice. Keys remain byte-identical across bundle migrations.
public enum Settings {
    /// macOS Tahoe can permanently block a `MenuBarExtra` using its old bundle
    /// identifier. Keep the old defaults domain as a migration source while
    /// the app uses the new identifier.
    private static let legacyBundleID = "com.jkun.token-usage-widget"
    private static let currentBundleID = "com.jkun.ration"
    private static let migrationKey = "ration.bundleIDMigration.v1"
    private static let migratedKeys = [
        "iconSource", "theme",
        "plan.codex", "plan.claude",
        "visibility.codex", "visibility.claude",
        "resetAlertsEnabled", "telegramAlertsEnabled", "emailAlertsEnabled",
        "emailRecipient", "telegramChatID", sentKey,
    ]

    private static var defaults: UserDefaults {
        let current = UserDefaults.standard
        guard Bundle.main.bundleIdentifier == currentBundleID,
              !current.bool(forKey: migrationKey) else { return current }

        if let legacy = UserDefaults(suiteName: legacyBundleID) {
            for key in migratedKeys where current.object(forKey: key) == nil {
                if let value = legacy.object(forKey: key) {
                    current.set(value, forKey: key)
                }
            }
        }
        current.set(true, forKey: migrationKey)
        return current
    }

    // MARK: Display

    public static var iconSource: IconSource {
        get { IconSource(rawValue: defaults.string(forKey: "iconSource") ?? "") ?? .auto }
        set { defaults.set(newValue.rawValue, forKey: "iconSource") }
    }

    public static var theme: WidgetTheme {
        get { WidgetTheme(rawValue: defaults.string(forKey: "theme") ?? "") ?? .original }
        set { defaults.set(newValue.rawValue, forKey: "theme") }
    }

    // MARK: Plans

    /// Only the plans these products actually sell.
    public static let planOptions: [Provider: [String]] = [
        .codex:  ["Plus", "Pro"],
        .claude: ["Pro", "Max 5x", "Max 20x"],
    ]

    public static func plan(_ provider: Provider) -> PlanChoice {
        PlanChoice(stored: defaults.string(forKey: "plan.\(provider.rawValue)") ?? "")
    }

    public static func setPlan(_ provider: Provider, _ choice: PlanChoice) {
        defaults.set(choice.storedValue, forKey: "plan.\(provider.rawValue)")
    }

    // MARK: Provider visibility

    public static func visibility(_ provider: Provider) -> ProviderVisibility {
        ProviderVisibility(rawValue: defaults.string(forKey: "visibility.\(provider.rawValue)") ?? "")
            ?? .auto
    }

    public static func setVisibility(_ provider: Provider, _ visibility: ProviderVisibility) {
        defaults.set(visibility.rawValue, forKey: "visibility.\(provider.rawValue)")
    }

    // MARK: Alert channels

    public static var localAlertsEnabled: Bool {
        get { defaults.bool(forKey: "resetAlertsEnabled") }
        set { defaults.set(newValue, forKey: "resetAlertsEnabled") }
    }

    public static var telegramAlertsEnabled: Bool {
        get { defaults.bool(forKey: "telegramAlertsEnabled") }
        set { defaults.set(newValue, forKey: "telegramAlertsEnabled") }
    }

    public static var emailAlertsEnabled: Bool {
        get { defaults.bool(forKey: "emailAlertsEnabled") }
        set { defaults.set(newValue, forKey: "emailAlertsEnabled") }
    }

    /// Empty by default. A recipient address is user data; shipping one in
    /// source is how a maintainer's inbox ends up in a public repository.
    public static var emailRecipient: String {
        get { defaults.string(forKey: "emailRecipient") ?? "" }
        set { defaults.set(newValue, forKey: "emailRecipient") }
    }

    public static var telegramChatID: String? {
        get { defaults.string(forKey: "telegramChatID") }
        set { defaults.set(newValue, forKey: "telegramChatID") }
    }

    // MARK: Delivered-alert ledger

    private static let sentKey = "sentAlertIDs"
    private static let sentLimit = 240

    /// IDs already delivered, so a restart or a re-derived estimate cannot make
    /// the same reset notify twice.
    public static var sentAlertIDs: [String] {
        get { defaults.stringArray(forKey: sentKey) ?? [] }
        set { defaults.set(Array(newValue.suffix(sentLimit)), forKey: sentKey) }
    }
}

/// A valid email address for our purposes: exactly one @, non-empty on both
/// sides, no whitespace, and a dot in the domain.
public func isPlausibleEmail(_ value: String) -> Bool {
    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.contains(where: { $0.isWhitespace }) else { return false }
    let parts = trimmed.split(separator: "@", omittingEmptySubsequences: false)
    guard parts.count == 2, !parts[0].isEmpty, parts[1].contains(".") else { return false }
    return !parts[1].hasPrefix(".") && !parts[1].hasSuffix(".")
}
