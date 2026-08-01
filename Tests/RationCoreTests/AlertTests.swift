import XCTest
@testable import RationCore

final class AlertEventTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func usage(_ provider: Provider, _ windows: [UsageWindow]) -> ProviderUsage {
        ProviderUsage(provider: provider, windows: windows, sampledAt: now)
    }

    func testSchedulesEveryWindowWithAKnownLength() {
        let events = AlertEvent.events(from: [
            usage(.codex, [
                UsageWindow(kind: .minutes(10080), usedPercent: 40,
                            resetsAt: now.addingTimeInterval(3 * 86_400)),
                UsageWindow(kind: .minutes(1440), usedPercent: 10,
                            resetsAt: now.addingTimeInterval(4_000)),
            ]),
            usage(.claude, [
                UsageWindow(kind: .minutes(300), usedPercent: 55,
                            resetsAt: now.addingTimeInterval(1_800), resetIsEstimate: true),
            ]),
        ], now: now)

        // The daily Codex window used to be dropped entirely: alert routing
        // matched on the label "5시간 한도"/"주간 한도" and nothing else.
        XCTAssertEqual(events.count, 3)
        XCTAssertEqual(events.map(\.windowKey), ["m300", "m1440", "m10080"])
        XCTAssertTrue(events[0].isEstimate)
        XCTAssertEqual(events[0].provider, .claude)
    }

    func testSchedulesAnExhaustionAlertAtZeroRemaining() throws {
        let reset = now.addingTimeInterval(1_800)
        let events = AlertEvent.events(from: [
            usage(.codex, [UsageWindow(kind: .minutes(300), usedPercent: 100,
                                       resetsAt: reset)])
        ], now: now)

        let exhausted = try XCTUnwrap(events.first { $0.kind == .exhausted })
        XCTAssertEqual(exhausted.dueAt, now)
        XCTAssertEqual(exhausted.resetsAt, reset)
        XCTAssertEqual(exhausted.title, "Codex 5시간 한도 사용량 소진")
        XCTAssertEqual(exhausted.body, "사용 가능량이 0%입니다.")
    }

    func testDoesNotScheduleExhaustionWhileResetIsAwaitingConfirmation() {
        let events = AlertEvent.events(from: [
            usage(.claude, [UsageWindow(kind: .minutes(300), usedPercent: 100,
                                        resetsAt: now.addingTimeInterval(-60),
                                        resetIsEstimate: true,
                                        awaitingResetConfirmation: true)])
        ], now: now)
        XCTAssertTrue(events.isEmpty)
    }

    func testDoesNotScheduleExhaustionFromAStaleSnapshot() {
        var stale = usage(.codex, [UsageWindow(kind: .minutes(300), usedPercent: 100,
                                               resetsAt: now.addingTimeInterval(1_800))])
        stale.sampledAt = now.addingTimeInterval(-ProviderUsage.staleAfter - 1)

        let events = AlertEvent.events(from: [stale], now: now)
        XCTAssertFalse(events.contains { $0.kind == .exhausted })
    }

    func testExhaustionIdentityIsStableForTheSameReset() {
        let reset = now.addingTimeInterval(1_800)
        let first = AlertEvent.events(from: [
            usage(.codex, [UsageWindow(kind: .minutes(300), usedPercent: 100, resetsAt: reset)])
        ], now: now)
        let later = AlertEvent.events(from: [
            usage(.codex, [UsageWindow(kind: .minutes(300), usedPercent: 100, resetsAt: reset)])
        ], now: now.addingTimeInterval(15))

        XCTAssertEqual(first.filter { $0.kind == .exhausted }.map(\.id),
                       later.filter { $0.kind == .exhausted }.map(\.id))
    }

    func testWindowsWithoutAKnownLengthAreNotScheduled() {
        let events = AlertEvent.events(from: [
            usage(.codex, [UsageWindow(kind: .named("기타 한도"), usedPercent: 20,
                                       resetsAt: now.addingTimeInterval(3_600))]),
        ], now: now)
        XCTAssertTrue(events.isEmpty)
    }

    func testWindowsWithoutOrWithPastResetsAreNotScheduled() {
        let events = AlertEvent.events(from: [
            usage(.codex, [
                UsageWindow(kind: .minutes(300), usedPercent: 20, resetsAt: nil),
                UsageWindow(kind: .minutes(1440), usedPercent: 20,
                            resetsAt: now.addingTimeInterval(-60)),
                UsageWindow(kind: .minutes(10080), usedPercent: 20,
                            resetsAt: now.addingTimeInterval(30)),  // inside lead time
            ]),
        ], now: now)
        XCTAssertTrue(events.isEmpty)
    }

    /// The review's requirement: receiving the same resetsAt any number of times
    /// must yield exactly one alert identity.
    func testRepeatedSnapshotsCollapseToOneIdentity() {
        let window = UsageWindow(kind: .minutes(300), usedPercent: 33,
                                 resetsAt: now.addingTimeInterval(1_200))
        var ids = Set<String>()
        for _ in 0..<100 {
            ids.formUnion(AlertEvent.events(from: [usage(.codex, [window])], now: now).map(\.id))
        }
        XCTAssertEqual(ids.count, 1)
    }

    func testANewRolloverGetsANewIdentity() {
        let first = AlertEvent.events(from: [usage(.codex, [
            UsageWindow(kind: .minutes(300), usedPercent: 90, resetsAt: now.addingTimeInterval(600)),
        ])], now: now)
        let second = AlertEvent.events(from: [usage(.codex, [
            UsageWindow(kind: .minutes(300), usedPercent: 5,
                        resetsAt: now.addingTimeInterval(600 + 5 * 3600)),
        ])], now: now)

        XCTAssertNotEqual(first.first?.id, second.first?.id)
    }

    /// Identity must survive a label change, because a label is a translation and
    /// a schedule is a promise.
    func testIdentityIgnoresTheDisplayLabel() {
        let reset = now.addingTimeInterval(900)
        let byMinutes = AlertEvent(provider: .codex, windowKey: WindowKind.minutes(300).alertKey,
                                   label: "5시간 한도", resetsAt: reset, isEstimate: false)
        let relabelled = AlertEvent(provider: .codex, windowKey: WindowKind.minutes(300).alertKey,
                                    label: "5-hour limit", resetsAt: reset, isEstimate: false)
        XCTAssertEqual(byMinutes.id, relabelled.id)
    }

    func testEventsAreOrderedByDeadline() {
        let events = AlertEvent.events(from: [
            usage(.codex, [UsageWindow(kind: .minutes(10080), usedPercent: 1,
                                       resetsAt: now.addingTimeInterval(80_000))]),
            usage(.claude, [UsageWindow(kind: .minutes(300), usedPercent: 1,
                                        resetsAt: now.addingTimeInterval(900))]),
        ], now: now)
        XCTAssertEqual(events.map(\.provider), [.claude, .codex])
    }

    func testEstimatedResetsSaySoInTheBody() {
        let estimated = AlertEvent(provider: .claude, windowKey: "m300", label: "5시간 한도",
                                   resetsAt: now, isEstimate: true)
        let reported = AlertEvent(provider: .codex, windowKey: "m300", label: "5시간 한도",
                                  resetsAt: now, isEstimate: false)
        XCTAssertTrue(estimated.body.contains("추정"))
        XCTAssertFalse(reported.body.contains("추정"))
        XCTAssertEqual(reported.title, "Codex 5시간 한도 초기화")
    }
}

final class FormattingTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testPercentIsWholeNumbers() {
        XCTAssertEqual(fmtPercent(0), "0%")
        XCTAssertEqual(fmtPercent(62.4), "62%")
    }

    func testResetShowsClockAndDistance() throws {
        let text = try XCTUnwrap(fmtReset(now.addingTimeInterval(3 * 3600 + 12 * 60), now: now))
        XCTAssertTrue(text.contains("3시간 12분 후"), text)
        XCTAssertFalse(text.hasPrefix("약"), "공급자 보고 시각에 약을 붙여선 안 된다")
    }

    func testEstimatesArePrefixed() throws {
        let text = try XCTUnwrap(fmtReset(now.addingTimeInterval(1_800), estimate: true, now: now))
        XCTAssertTrue(text.hasPrefix("약 "), text)
    }

    func testMultiDayDistance() throws {
        let text = try XCTUnwrap(fmtReset(now.addingTimeInterval(2 * 86_400 + 3 * 3600), now: now))
        XCTAssertTrue(text.contains("2일 3시간 후"), text)
    }

    func testExpiredWindowSaysSo() throws {
        let text = try XCTUnwrap(fmtReset(now.addingTimeInterval(-60), now: now))
        XCTAssertTrue(text.contains("창 만료"), text)
    }

    func testNilResetHasNoText() {
        XCTAssertNil(fmtReset(nil))
    }

    func testAgeBuckets() {
        XCTAssertEqual(fmtAge(nil), "알 수 없음")
        XCTAssertEqual(fmtAge(now.addingTimeInterval(-30), now: now), "방금")
        XCTAssertEqual(fmtAge(now.addingTimeInterval(-600), now: now), "10분 전")
        XCTAssertEqual(fmtAge(now.addingTimeInterval(-7_200), now: now), "2시간 전")
        XCTAssertEqual(fmtAge(now.addingTimeInterval(-3 * 86_400), now: now), "3일 전")
    }
}

final class PressureTests: XCTestCase {
    /// State is never conveyed by colour alone; the word is part of the contract.
    func testThresholdsAndWords() {
        XCTAssertEqual(Pressure(remaining: 100).word, "여유")
        XCTAssertEqual(Pressure(remaining: 40).word, "여유")
        XCTAssertEqual(Pressure(remaining: 39.9).word, "주의")
        XCTAssertEqual(Pressure(remaining: 15).word, "주의")
        XCTAssertEqual(Pressure(remaining: 14.9).word, "부족")
        XCTAssertEqual(Pressure(remaining: 0).word, "부족")
    }

    func testEachStateHasADistinctWord() {
        XCTAssertEqual(Set(Pressure.allCases.map(\.word)).count, Pressure.allCases.count)
    }
}

final class ProcessRunnerTests: XCTestCase {
    func testCapturesOutputAndStatus() throws {
        let result = try XCTUnwrap(ProcessRunner.run(URL(fileURLWithPath: "/bin/sh"),
                                                    arguments: ["-c", "echo hello; echo oops 1>&2; exit 3"]))
        XCTAssertEqual(result.status, 3)
        XCTAssertEqual(result.outputText.trimmingCharacters(in: .whitespacesAndNewlines), "hello")
        XCTAssertTrue(result.errorText.contains("oops"))
        XCTAssertFalse(result.timedOut)
    }

    /// The old helper waited for exit before draining the pipe, so any child
    /// writing past the ~64 KB pipe buffer deadlocked the refresh thread forever.
    func testLargeOutputDoesNotDeadlock() throws {
        let result = try XCTUnwrap(ProcessRunner.run(
            URL(fileURLWithPath: "/bin/sh"),
            arguments: ["-c", "yes 0123456789abcdef | head -40000"],
            timeout: 30))
        XCTAssertEqual(result.status, 0)
        XCTAssertGreaterThan(result.standardOutput.count, 600_000)
        XCTAssertFalse(result.timedOut)
    }

    func testLargeStderrDoesNotDeadlock() throws {
        let result = try XCTUnwrap(ProcessRunner.run(
            URL(fileURLWithPath: "/bin/sh"),
            arguments: ["-c", "yes error-line | head -20000 1>&2"],
            timeout: 30))
        XCTAssertGreaterThan(result.standardError.count, 200_000)
        XCTAssertFalse(result.timedOut)
    }

    func testStdinIsDeliveredAndClosed() throws {
        let result = try XCTUnwrap(ProcessRunner.run(URL(fileURLWithPath: "/bin/cat"),
                                                    input: Data("from stdin".utf8)))
        XCTAssertEqual(result.outputText, "from stdin")
        XCTAssertEqual(result.status, 0)
    }

    func testHangingChildIsTerminated() throws {
        let started = Date()
        let result = try XCTUnwrap(ProcessRunner.run(URL(fileURLWithPath: "/bin/sh"),
                                                    arguments: ["-c", "sleep 30"],
                                                    timeout: 1))
        XCTAssertTrue(result.timedOut)
        XCTAssertLessThan(Date().timeIntervalSince(started), 10)
    }

    func testMissingExecutableReturnsNil() {
        XCTAssertNil(ProcessRunner.run(URL(fileURLWithPath: "/usr/bin/definitely-not-here")))
    }
}
