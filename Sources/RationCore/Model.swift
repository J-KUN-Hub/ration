import Foundation

// MARK: - Providers

public enum Provider: String, Sendable, CaseIterable, Codable {
    case codex, claude

    /// Section heading.
    public var title: String {
        switch self {
        case .codex:  return "Codex"
        case .claude: return "Claude Code"
        }
    }

    /// Short form for alerts and tooltips.
    public var shortName: String {
        switch self {
        case .codex:  return "Codex"
        case .claude: return "Claude"
        }
    }

    /// Two-letter badge for the menu bar, where space is measured in pixels.
    public var badge: String {
        switch self {
        case .codex:  return "Cx"
        case .claude: return "Cl"
        }
    }
}

// MARK: - Window identity

/// A usage window, identified by its LENGTH rather than by its display label.
///
/// Alert routing used to match on the Korean label ("5시간 한도"). That silently
/// dropped any window whose label changed shape — and providers do change their
/// windows: Codex retired its 5-hour window and made `primary` the 7-day one.
/// A label is for humans; `alertKey` is for code. Never mix the two.
public enum WindowKind: Sendable, Hashable, Codable {
    /// Provider reported a window length in minutes.
    case minutes(Int)
    /// Provider named a window but gave no length. Cannot be scheduled against.
    case named(String)

    public var label: String {
        switch self {
        case .minutes(let m): return WindowKind.label(minutes: m)
        case .named(let name): return name
        }
    }

    public static func label(minutes: Int) -> String {
        switch minutes {
        case 10080: return "주간 한도"
        case 1440:  return "일간 한도"
        case 300:   return "5시간 한도"
        default:
            if minutes < 60 { return "\(minutes)분 한도" }
            if minutes < 1440 { return unitLabel(Double(minutes) / 60, "시간") }
            return unitLabel(Double(minutes) / 1440, "일")
        }
    }

    private static func unitLabel(_ value: Double, _ unit: String) -> String {
        value == value.rounded()
            ? "\(Int(value))\(unit) 한도"
            : String(format: "%.1f\(unit) 한도", value)
    }

    /// Stable, language-independent key used for notification identifiers.
    public var alertKey: String {
        switch self {
        case .minutes(let m):  return "m\(m)"
        case .named(let name): return "n\(name.lowercased())"
        }
    }

    /// Only a window with a known length can be scheduled against, because
    /// without a length we cannot tell an estimate from a fact.
    public var isSchedulable: Bool {
        if case .minutes = self { return true }
        return false
    }
}

/// One usage window. Providers report how much is *used*; the battery metaphor
/// means *remaining*, so keep both and never mix them up — a gauge filled to 73%
/// must mean "73% left", not "73% burned".
public struct UsageWindow: Sendable, Hashable {
    public var kind: WindowKind
    public var usedPercent: Double
    public var resetsAt: Date?
    /// True when resetsAt was derived from sample history rather than reported by
    /// the provider. Shown with "약" so an estimate never poses as a fact.
    public var resetIsEstimate: Bool
    /// The estimated reset boundary passed without a real counter drop. The raw
    /// percentage remains available as a historical fact, but a newer timestamp
    /// repeating that value does not confirm a new window.
    public var awaitingResetConfirmation: Bool

    public init(kind: WindowKind,
                usedPercent: Double,
                resetsAt: Date? = nil,
                resetIsEstimate: Bool = false,
                awaitingResetConfirmation: Bool = false) {
        self.kind = kind
        self.usedPercent = usedPercent
        self.resetsAt = resetsAt
        self.resetIsEstimate = resetIsEstimate
        self.awaitingResetConfirmation = awaitingResetConfirmation
    }

    public var label: String { kind.label }
    public var remainingPercent: Double { min(100, max(0, 100 - usedPercent)) }
    /// Current display value. A stale pre-reset sample is neither 0% nor 100%:
    /// the honest answer is unknown until a post-reset sample arrives.
    public var displayRemainingPercent: Double? {
        awaitingResetConfirmation ? nil : remainingPercent
    }
}

// MARK: - Snapshot

/// What one provider currently reports. Absence is modelled explicitly:
/// `windows` empty + `error` set means "we do not know", which must never be
/// rendered as 0% remaining.
public struct ProviderUsage: Sendable {
    public static let staleAfter: TimeInterval = 15 * 60

    public var provider: Provider
    public var windows: [UsageWindow]
    /// Reported by the provider (Codex only). nil means detection is impossible.
    public var detectedPlan: String?
    public var creditBalance: String?
    public var sampledAt: Date?
    public var error: String?
    /// Whether this provider's local data source exists on this machine at all.
    ///
    /// "The tool is not here" and "the tool is here but idle" are different facts
    /// and used to collapse into one error line. Someone who only uses Claude was
    /// shown a permanent "최근 Codex 세션 없음" they could never clear.
    public var sourceExists: Bool

    public init(provider: Provider,
                windows: [UsageWindow] = [],
                detectedPlan: String? = nil,
                creditBalance: String? = nil,
                sampledAt: Date? = nil,
                error: String? = nil,
                sourceExists: Bool = true) {
        self.provider = provider
        self.windows = windows
        self.detectedPlan = detectedPlan
        self.creditBalance = creditBalance
        self.sampledAt = sampledAt
        self.error = error
        self.sourceExists = sourceExists
    }

    /// Lowest current quota across this provider's windows, or nil when any
    /// window is awaiting confirmation. Picking another window would hide the
    /// fact that one of the provider's limits is currently unknown.
    public var remainingPercent: Double? {
        guard !windows.isEmpty else { return nil }
        let values = windows.compactMap(\.displayRemainingPercent)
        guard values.count == windows.count else { return nil }
        return values.min()
    }

    /// Moves elapsed Claude estimates into an explicit confirmation-pending
    /// state. This is deliberately time-derived so the refresh timer can update
    /// the UI even when the underlying file fingerprint has not changed.
    public func reconcilingElapsedEstimatedResets(now: Date = Date()) -> ProviderUsage {
        guard provider == .claude else { return self }
        var result = self
        result.windows = windows.map { window in
            var reconciled = window
            reconciled.awaitingResetConfirmation = false
            guard window.resetIsEstimate,
                  let reset = window.resetsAt,
                  reset <= now else { return reconciled }
            reconciled.awaitingResetConfirmation = true
            return reconciled
        }
        return result
    }

    public func isStale(now: Date = Date()) -> Bool {
        guard let sampledAt else { return true }
        return now.timeIntervalSince(sampledAt) > Self.staleAfter
    }
}

// MARK: - Validation

/// Rejects impossible provider values instead of rendering them.
///
/// A negative or >100 `used_percent` used to sail straight through and paint a
/// full green gauge labelled 여유, which is the single most dangerous failure
/// mode this widget has: it tells you to keep working right as you run dry.
public enum Sanity {
    /// Windows further out than this are treated as unreported.
    public static let resetHorizon: TimeInterval = 40 * 86_400
    /// A reset slightly in the past is normal (the window just rolled).
    public static let resetBackstop: TimeInterval = -86_400

    public static func percent(_ value: Double?) -> Double? {
        guard let value, value.isFinite, value >= -0.5, value <= 100.5 else { return nil }
        return min(100, max(0, value))
    }

    public static func minutes(_ value: Double?) -> Int? {
        guard let value, value.isFinite, value >= 1, value <= 366 * 1440 else { return nil }
        return Int(value.rounded())
    }

    public static func reset(epochSeconds: Double?, now: Date = Date()) -> Date? {
        guard let epochSeconds, epochSeconds.isFinite, epochSeconds > 0 else { return nil }
        let date = Date(timeIntervalSince1970: epochSeconds)
        let delta = date.timeIntervalSince(now)
        guard delta > resetBackstop, delta < resetHorizon else { return nil }
        return date
    }
}

// MARK: - Plan labelling

/// How a provider's plan label is chosen.
///
/// Codex CAN be detected: `rate_limits.plan_type` arrives with every API
/// response. Claude cannot — its only local hint was a slug inside a
/// V8-serialised IndexedDB blob that vanished when the store was rewritten.
/// So Claude stays manual rather than guessing.
public enum PlanChoice: Sendable, Equatable {
    case auto
    case hidden
    case explicit(String)

    public var storedValue: String {
        switch self {
        case .auto:               return ""
        case .hidden:             return "none"
        case .explicit(let name): return name
        }
    }

    public init(stored: String) {
        switch stored {
        case "":     self = .auto
        case "none": self = .hidden
        default:     self = .explicit(stored)
        }
    }

    public func resolve(detected: String?) -> String? {
        switch self {
        case .auto:               return detected
        case .hidden:             return nil
        case .explicit(let name): return name
        }
    }
}

/// Maps OpenAI's plan slug to its product name.
public func codexPlanName(_ slug: String?) -> String? {
    switch slug {
    case "plus":     return "Plus"
    case "pro":      return "Pro"
    case "business": return "Business"
    case "free":     return "Free"
    default:         return nil
    }
}

// MARK: - Display preferences

/// Whether a provider's section appears at all.
///
/// Plenty of people use only one of these two tools. `auto` keeps the widget out
/// of their way without making them configure anything: a provider whose data
/// source is absent from the machine is simply not shown.
public enum ProviderVisibility: String, Sendable, CaseIterable {
    /// Show when the provider's local source exists.
    case auto
    /// Always show, even when the source is missing. Useful right after
    /// installing a tool, before the first session exists.
    case shown
    /// Never show.
    case hidden

    public var label: String {
        switch self {
        case .auto:   return "자동 (설치된 경우 표시)"
        case .shown:  return "항상 표시"
        case .hidden: return "숨김"
        }
    }

    public func isVisible(sourceExists: Bool) -> Bool {
        switch self {
        case .auto:   return sourceExists
        case .shown:  return true
        case .hidden: return false
        }
    }
}

/// Which provider the menu bar gauge should track.
public enum IconSource: String, Sendable, CaseIterable {
    case auto, codex, claude

    public var label: String {
        switch self {
        case .auto:   return "자동 (가장 빡빡한 창)"
        case .codex:  return "Codex"
        case .claude: return "Claude Code"
        }
    }

    public var provider: Provider? {
        switch self {
        case .auto:   return nil
        case .codex:  return .codex
        case .claude: return .claude
        }
    }
}

/// Themes only change the expanded, click-to-open presentation. The status bar
/// keeps the compact battery in every theme.
///
/// Every theme must render the same facts — window label, remaining percent,
/// state word, used percent, reset time, plan, sample age. A theme is a change of
/// clothes, never a change of content.
public enum WidgetTheme: String, Sendable, CaseIterable {
    /// Horizontal capsule meters in a plain list.
    case original
    /// Ornate dark card with liquid vessels.
    case reliquary
    /// Airy card with ring meters.
    case halo
    /// Monospaced block bars on a dark console surface.
    case terminal
    /// Vertical reservoirs filling from the bottom.
    case tide

    public var label: String { rawValue.uppercased() }

    /// One line describing the look, for the picker's help text.
    public var summary: String {
        switch self {
        case .original:  return "가로 미터 목록"
        case .reliquary: return "어두운 장식 카드와 액체 용기"
        case .halo:      return "밝은 카드와 링 미터"
        case .terminal:  return "모노스페이스 콘솔 블록 바"
        case .tide:      return "아래에서 차오르는 세로 저수조"
        }
    }
}
