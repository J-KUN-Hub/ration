import XCTest
@testable import RationCore

final class WindowKindTests: XCTestCase {
    func testKnownWindowLengthsGetProductLabels() {
        XCTAssertEqual(WindowKind.minutes(300).label, "5시간 한도")
        XCTAssertEqual(WindowKind.minutes(1440).label, "일간 한도")
        XCTAssertEqual(WindowKind.minutes(10080).label, "주간 한도")
    }

    func testUnknownWindowLengthsAreDescribedNotGuessed() {
        XCTAssertEqual(WindowKind.minutes(30).label, "30분 한도")
        XCTAssertEqual(WindowKind.minutes(180).label, "3시간 한도")
        XCTAssertEqual(WindowKind.minutes(4320).label, "3일 한도")
        XCTAssertEqual(WindowKind.minutes(90).label, "1.5시간 한도")
    }

    /// The alert key must not move when a label is retranslated or reshaped.
    /// This is the regression that silently disabled alerts when a provider
    /// changed a window length.
    func testAlertKeyIsIndependentOfDisplayLabel() {
        XCTAssertEqual(WindowKind.minutes(300).alertKey, "m300")
        XCTAssertEqual(WindowKind.minutes(10080).alertKey, "m10080")
        XCTAssertNotEqual(WindowKind.minutes(300).alertKey, WindowKind.minutes(301).alertKey)
    }

    func testOnlyLengthKnownWindowsAreSchedulable() {
        XCTAssertTrue(WindowKind.minutes(300).isSchedulable)
        XCTAssertFalse(WindowKind.named("기타 한도").isSchedulable)
    }
}

final class SanityTests: XCTestCase {
    func testPercentAcceptsTheFullLegalRange() {
        XCTAssertEqual(Sanity.percent(0), 0)
        XCTAssertEqual(Sanity.percent(100), 100)
        XCTAssertEqual(Sanity.percent(42.5), 42.5)
    }

    func testPercentRejectsImpossibleValues() {
        XCTAssertNil(Sanity.percent(nil))
        XCTAssertNil(Sanity.percent(-7))
        XCTAssertNil(Sanity.percent(140))
        XCTAssertNil(Sanity.percent(.nan))
        XCTAssertNil(Sanity.percent(.infinity))
    }

    /// Float noise around the boundaries is clamped, not rejected.
    func testPercentClampsBoundaryNoise() {
        XCTAssertEqual(Sanity.percent(-0.2), 0)
        XCTAssertEqual(Sanity.percent(100.4), 100)
    }

    func testResetRejectsAncientAndAbsurdTimestamps() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertNil(Sanity.reset(epochSeconds: 0, now: now))
        XCTAssertNil(Sanity.reset(epochSeconds: nil, now: now))
        // Two days in the past: the window is long gone.
        XCTAssertNil(Sanity.reset(epochSeconds: now.timeIntervalSince1970 - 2 * 86_400, now: now))
        // A year out: not a subscription window.
        XCTAssertNil(Sanity.reset(epochSeconds: now.timeIntervalSince1970 + 365 * 86_400, now: now))
    }

    func testResetKeepsPlausibleWindows() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let soon = now.timeIntervalSince1970 + 3_600
        XCTAssertEqual(Sanity.reset(epochSeconds: soon, now: now)?.timeIntervalSince1970, soon)
        // Just rolled over a few minutes ago is normal.
        let justPast = now.timeIntervalSince1970 - 300
        XCTAssertNotNil(Sanity.reset(epochSeconds: justPast, now: now))
    }

    func testMinutesRejectsNonsense() {
        XCTAssertNil(Sanity.minutes(0))
        XCTAssertNil(Sanity.minutes(-300))
        XCTAssertNil(Sanity.minutes(.nan))
        XCTAssertEqual(Sanity.minutes(300), 300)
        XCTAssertEqual(Sanity.minutes(299.6), 300)
    }
}

final class UsageWindowTests: XCTestCase {
    /// Used and remaining are opposite ends of the same fact and have been
    /// confused before. A gauge filled to 73% means 73% LEFT.
    func testRemainingIsTheComplementOfUsed() {
        XCTAssertEqual(UsageWindow(kind: .minutes(300), usedPercent: 27).remainingPercent, 73)
        XCTAssertEqual(UsageWindow(kind: .minutes(300), usedPercent: 0).remainingPercent, 100)
        XCTAssertEqual(UsageWindow(kind: .minutes(300), usedPercent: 100).remainingPercent, 0)
    }

    func testProviderUsageReportsUnknownRatherThanZero() {
        let empty = ProviderUsage(provider: .codex, error: "최근 Codex 세션 없음")
        XCTAssertNil(empty.remainingPercent, "데이터 없음은 0%가 아니라 nil이어야 한다")
    }

    func testTightestWindowWins() {
        let usage = ProviderUsage(provider: .codex, windows: [
            UsageWindow(kind: .minutes(300), usedPercent: 10),
            UsageWindow(kind: .minutes(10080), usedPercent: 88),
        ])
        XCTAssertEqual(usage.remainingPercent, 12)
    }

    func testStalenessNeedsASample() {
        let now = Date()
        XCTAssertTrue(ProviderUsage(provider: .codex).isStale(now: now))
        XCTAssertFalse(ProviderUsage(provider: .codex, sampledAt: now).isStale(now: now))
        XCTAssertTrue(ProviderUsage(provider: .codex,
                                    sampledAt: now.addingTimeInterval(-16 * 60)).isStale(now: now))
    }
}

final class PlanChoiceTests: XCTestCase {
    func testRoundTripsThroughStorage() {
        for choice: PlanChoice in [.auto, .hidden, .explicit("Max 20x")] {
            XCTAssertEqual(PlanChoice(stored: choice.storedValue), choice)
        }
    }

    func testResolutionRules() {
        XCTAssertEqual(PlanChoice.auto.resolve(detected: "Pro"), "Pro")
        XCTAssertNil(PlanChoice.auto.resolve(detected: nil))
        XCTAssertNil(PlanChoice.hidden.resolve(detected: "Pro"))
        XCTAssertEqual(PlanChoice.explicit("Max 5x").resolve(detected: "Pro"), "Max 5x")
    }

    func testCodexSlugMapping() {
        XCTAssertEqual(codexPlanName("plus"), "Plus")
        XCTAssertEqual(codexPlanName("pro"), "Pro")
        XCTAssertNil(codexPlanName("enterprise-preview"))
        XCTAssertNil(codexPlanName(nil))
    }
}

final class EmailValidationTests: XCTestCase {
    func testAcceptsOrdinaryAddresses() {
        XCTAssertTrue(isPlausibleEmail("someone@example.com"))
        XCTAssertTrue(isPlausibleEmail("  someone@example.co.kr  "))
    }

    func testRejectsMalformedAddresses() {
        XCTAssertFalse(isPlausibleEmail(""))
        XCTAssertFalse(isPlausibleEmail("someone"))
        XCTAssertFalse(isPlausibleEmail("someone@localhost"))
        XCTAssertFalse(isPlausibleEmail("a@b@example.com"))
        XCTAssertFalse(isPlausibleEmail("some one@example.com"))
        XCTAssertFalse(isPlausibleEmail("@example.com"))
        XCTAssertFalse(isPlausibleEmail("someone@.com"))
    }
}

final class WidgetThemeTests: XCTestCase {
    func testFiveThemesAreOffered() {
        XCTAssertEqual(WidgetTheme.allCases.count, 5)
    }

    /// Raw values are persisted in UserDefaults. Renaming one silently resets a
    /// user's chosen skin, so they are pinned here.
    func testRawValuesArePinned() {
        XCTAssertEqual(WidgetTheme.allCases.map(\.rawValue),
                       ["original", "reliquary", "halo", "terminal", "tide"])
    }

    func testUnknownStoredValueFallsBackToOriginal() {
        XCTAssertNil(WidgetTheme(rawValue: "signal"))
    }

    func testLabelsAndSummariesAreDistinctAndPresent() {
        XCTAssertEqual(Set(WidgetTheme.allCases.map(\.label)).count, 5)
        XCTAssertEqual(Set(WidgetTheme.allCases.map(\.summary)).count, 5)
        for theme in WidgetTheme.allCases {
            XCTAssertFalse(theme.summary.isEmpty, "\(theme.label) 설명 누락")
        }
    }
}

final class ProviderVisibilityTests: XCTestCase {
    /// Someone who only uses Claude should not be shown a permanent Codex error
    /// they can never clear.
    func testAutoHidesAProviderWithNoLocalSource() {
        XCTAssertFalse(ProviderVisibility.auto.isVisible(sourceExists: false))
        XCTAssertTrue(ProviderVisibility.auto.isVisible(sourceExists: true))
    }

    /// "Always show" exists for the gap right after installing a tool, before it
    /// has written anything.
    func testExplicitChoicesIgnoreTheSource() {
        XCTAssertTrue(ProviderVisibility.shown.isVisible(sourceExists: false))
        XCTAssertFalse(ProviderVisibility.hidden.isVisible(sourceExists: true))
    }

    /// Raw values persist in UserDefaults.
    func testRawValuesArePinned() {
        XCTAssertEqual(ProviderVisibility.allCases.map(\.rawValue), ["auto", "shown", "hidden"])
        XCTAssertNil(ProviderVisibility(rawValue: "sometimes"))
    }

    /// An idle-but-installed provider still shows, because "no recent session" is
    /// a real thing to report, unlike "you do not use this tool".
    func testInstalledButIdleProviderStaysVisible() {
        let idle = ProviderUsage(provider: .codex,
                                 error: "최근 14일 Codex 세션 없음",
                                 sourceExists: true)
        XCTAssertTrue(ProviderVisibility.auto.isVisible(sourceExists: idle.sourceExists))
        XCTAssertNil(idle.remainingPercent)
    }

    func testUsageDefaultsToSourcePresent() {
        XCTAssertTrue(ProviderUsage(provider: .claude).sourceExists)
    }
}
