import XCTest
@testable import RationCore

final class CodexSourceTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func line(_ limits: [String: Any]) -> String {
        let object: [String: Any] = ["type": "event_msg", "payload": ["rate_limits": limits]]
        let data = try! JSONSerialization.data(withJSONObject: object)
        return String(data: data, encoding: .utf8)!
    }

    func testReadsEveryReportedWindowAndLabelsItByLength() {
        let usage = CodexSource().parse(line: line([
            "plan_type": "pro",
            "primary": ["used_percent": 41.5, "window_minutes": 10080,
                        "resets_at": now.timeIntervalSince1970 + 3 * 86_400],
            "secondary": ["used_percent": 12, "window_minutes": 300,
                          "resets_at": now.timeIntervalSince1970 + 1_800],
        ]), now: now)

        XCTAssertNil(usage.error)
        XCTAssertEqual(usage.detectedPlan, "Pro")
        XCTAssertEqual(usage.windows.count, 2)
        XCTAssertEqual(usage.windows[0].kind, .minutes(10080))
        XCTAssertEqual(usage.windows[0].label, "주간 한도")
        XCTAssertEqual(usage.windows[1].kind, .minutes(300))
        XCTAssertFalse(usage.windows[0].resetIsEstimate)
        // Codex reports reset times, so nothing here is an estimate.
        XCTAssertEqual(usage.remainingPercent, 58.5)
    }

    /// `secondary` and `individual_limit` are null on a current account. A null
    /// window must be skipped, not turned into a zero.
    func testNullWindowsAreSkipped() {
        let usage = CodexSource().parse(line: line([
            "plan_type": "plus",
            "primary": ["used_percent": 5, "window_minutes": 10080],
            "secondary": NSNull(),
            "individual_limit": NSNull(),
        ]), now: now)

        XCTAssertEqual(usage.windows.count, 1)
        XCTAssertNil(usage.error)
    }

    func testOutOfRangePercentDiscardsTheWholeSnapshot() {
        let usage = CodexSource().parse(line: line([
            "primary": ["used_percent": 140, "window_minutes": 10080],
        ]), now: now)

        XCTAssertTrue(usage.windows.isEmpty)
        XCTAssertNotNil(usage.error)
        XCTAssertNil(usage.remainingPercent, "비정상 값은 100% 여유로 표시되어선 안 된다")
    }

    func testMissingWindowLengthFallsBackToAName() {
        let usage = CodexSource().parse(line: line([
            "primary": ["used_percent": 30, "window_name": "custom"],
        ]), now: now)

        XCTAssertEqual(usage.windows.first?.kind, .named("custom"))
        XCTAssertFalse(usage.windows[0].kind.isSchedulable)
    }

    func testAbsurdResetTimeIsDroppedButUsageIsKept() {
        let usage = CodexSource().parse(line: line([
            "primary": ["used_percent": 30, "window_minutes": 10080,
                        "resets_at": now.timeIntervalSince1970 + 400 * 86_400],
        ]), now: now)

        XCTAssertEqual(usage.windows.count, 1)
        XCTAssertNil(usage.windows[0].resetsAt)
    }

    func testCreditsAreReadWhenPresent() {
        let unlimited = CodexSource().parse(line: line([
            "primary": ["used_percent": 1, "window_minutes": 300],
            "credits": ["unlimited": true],
        ]), now: now)
        XCTAssertEqual(unlimited.creditBalance, "무제한")

        let balance = CodexSource().parse(line: line([
            "primary": ["used_percent": 1, "window_minutes": 300],
            "credits": ["unlimited": false, "balance": "12.40"],
        ]), now: now)
        XCTAssertEqual(balance.creditBalance, "12.40")
    }

    func testGarbageAndUnrelatedLinesProduceAnError() {
        XCTAssertNotNil(CodexSource().parse(line: "not json at all", now: now).error)
        XCTAssertNotNil(CodexSource().parse(line: #"{"payload":{}}"#, now: now).error)
        XCTAssertNotNil(CodexSource().parse(line: line([:]), now: now).error)
    }

    /// A missing sessions directory means Codex has never run here, which is a
    /// different fact from "Codex ran but not recently".
    func testMissingSessionsDirectoryReportsAnAbsentSource() {
        let source = CodexSource(root: URL(fileURLWithPath: "/tmp/does-not-exist-\(UUID().uuidString)"))
        XCTAssertFalse(source.sourceExists)
        let result = source.read(now: now)
        XCTAssertEqual(result?.usage.sourceExists, false)
        XCTAssertEqual(result?.usage.error, "Codex 사용 기록 없음")
        XCTAssertNil(result?.usage.remainingPercent)
    }

    func testEmptySessionsDirectoryReportsAnIdleSource() throws {
        let root = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("codex-idle-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let source = CodexSource(root: root)
        XCTAssertTrue(source.sourceExists)
        let result = source.read(now: now)
        XCTAssertEqual(result?.usage.sourceExists, true)
        XCTAssertEqual(result?.usage.error, "최근 14일 Codex 세션 없음")
    }

    func testReadPicksTheNewestSessionAndCachesOnFingerprint() throws {
        let root = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("codex-src-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let older = root.appendingPathComponent("older.jsonl")
        let newer = root.appendingPathComponent("newer.jsonl")
        try (line(["primary": ["used_percent": 90, "window_minutes": 300]]) + "\n").write(to: older, atomically: true, encoding: .utf8)
        try (line(["primary": ["used_percent": 10, "window_minutes": 300]]) + "\n").write(to: newer, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-600)], ofItemAtPath: older.path)

        let source = CodexSource(root: root)
        let first = try XCTUnwrap(source.read())
        XCTAssertEqual(first.usage.windows.first?.usedPercent, 10)

        // Same fingerprint: no work, no snapshot. The caller keeps what it has.
        XCTAssertNil(source.read(unchangedSince: first.fingerprint))
    }
}

final class ClaudeSourceTests: XCTestCase {
    private let base = Date(timeIntervalSince1970: 1_800_000_000)

    private func history(_ samples: [(minutesAgo: Double, fh: Double?, sd: Double?)],
                         now: Date) -> Data {
        let entries: [[String: Any]] = samples.map { sample in
            var bucket: [String: Any] = [:]
            if let fh = sample.fh { bucket["fh"] = fh }
            if let sd = sample.sd { bucket["sd"] = sd }
            return ["t": now.addingTimeInterval(-sample.minutesAgo * 60).timeIntervalSince1970 * 1000,
                    "u": bucket]
        }
        return try! JSONSerialization.data(withJSONObject: ["samples": entries])
    }

    func testLatestSampleDrivesTheSnapshot() {
        let data = history([(minutesAgo: 10, fh: 30, sd: 40),
                            (minutesAgo: 5, fh: 55, sd: 44)], now: base)
        let usage = ClaudeSource.parse(data: data, now: base)

        XCTAssertNil(usage.error)
        XCTAssertEqual(usage.windows.count, 2)
        XCTAssertEqual(usage.windows[0].kind, .minutes(300))
        XCTAssertEqual(usage.windows[0].usedPercent, 55)
        XCTAssertEqual(usage.windows[1].usedPercent, 44)
        XCTAssertEqual(usage.sampledAt, base.addingTimeInterval(-300))
    }

    func testSamplesAreSortedRatherThanTrusted() {
        // Deliberately out of order: the estimator's correctness depends on time
        // ordering, so ordering is enforced, not assumed.
        let data = history([(minutesAgo: 1, fh: 70, sd: 20),
                            (minutesAgo: 30, fh: 10, sd: 10)], now: base)
        let usage = ClaudeSource.parse(data: data, now: base)
        XCTAssertEqual(usage.windows.first?.usedPercent, 70)
    }

    func testInvalidPercentDiscardsTheSnapshot() {
        let data = history([(minutesAgo: 5, fh: 250, sd: 10)], now: base)
        let usage = ClaudeSource.parse(data: data, now: base)
        XCTAssertNotNil(usage.error)
        XCTAssertNil(usage.remainingPercent)
    }

    func testMissingFileMeansTheToolIsNotUsedHere() {
        let source = ClaudeSource(url: URL(fileURLWithPath: "/tmp/nope-\(UUID().uuidString).json"))
        let usage = source.read(now: base)?.usage
        XCTAssertEqual(usage?.sourceExists, false)
        XCTAssertEqual(usage?.error, "Claude 사용 기록 없음")
    }

    /// A malformed file is a problem to report, not a sign the tool is absent.
    func testMalformedHistoryStillCountsAsAPresentSource() {
        let usage = ClaudeSource.parse(data: Data("{}".utf8), now: base)
        XCTAssertNotNil(usage.error)
        XCTAssertTrue(usage.sourceExists)
    }

    // MARK: estimateReset

    private func series(_ points: [(minutesAgo: Double, value: Double)], now: Date) -> [ClaudeSample] {
        points.map { ClaudeSample(time: now.addingTimeInterval(-$0.minutesAgo * 60),
                                  values: ["fh": $0.value]) }
            .sorted { $0.time < $1.time }
    }

    /// The window's clock starts at first USE after the counter zeroes, not at the
    /// drop. Anchoring on the drop was off by up to 638 minutes in backtests
    /// because an idle window has not started counting yet.
    func testResetIsAnchoredOnFirstUseNotOnTheDrop() throws {
        let samples = series([
            (minutesAgo: 120, value: 80),   // previous window, nearly spent
            (minutesAgo: 115, value: 0),    // rolled over
            (minutesAgo: 110, value: 0),    // still idle
            (minutesAgo: 105, value: 0),    // still idle
            (minutesAgo: 100, value: 4),    // first use: clock starts here
            (minutesAgo: 5, value: 22),
        ], now: base)

        let estimate = try XCTUnwrap(ClaudeSource.estimateReset(samples: samples, key: "fh",
                                                               windowLength: 5 * 3600, now: base))
        let expected = base.addingTimeInterval(-100 * 60 + 5 * 3600)
        XCTAssertEqual(estimate.timeIntervalSince1970, expected.timeIntervalSince1970, accuracy: 1)
    }

    /// Closing the app across a rollover leaves a hole in the history. A wide gap
    /// cannot pin the open time, and a vague guess is worse than admitting we
    /// do not know.
    func testWideSampleGapRefusesToGuess() {
        let samples = series([
            (minutesAgo: 600, value: 70),
            (minutesAgo: 595, value: 0),
            (minutesAgo: 120, value: 30),   // 8 hours of silence before first use
        ], now: base)

        XCTAssertNil(ClaudeSource.estimateReset(samples: samples, key: "fh",
                                               windowLength: 5 * 3600, now: base))
    }

    func testNoRolloverInHistoryMeansNoEstimate() {
        let samples = series([
            (minutesAgo: 60, value: 10),
            (minutesAgo: 30, value: 20),
            (minutesAgo: 5, value: 30),
        ], now: base)

        XCTAssertNil(ClaudeSource.estimateReset(samples: samples, key: "fh",
                                               windowLength: 5 * 3600, now: base))
    }

    func testWindowStillIdleHasNoClockYet() {
        let samples = series([
            (minutesAgo: 30, value: 65),
            (minutesAgo: 20, value: 0),
            (minutesAgo: 10, value: 0),
        ], now: base)

        XCTAssertNil(ClaudeSource.estimateReset(samples: samples, key: "fh",
                                               windowLength: 5 * 3600, now: base))
    }

    func testStaleEstimateOlderThanAWholeWindowIsDropped() {
        // Rollover happened two full windows ago; whatever we would compute is
        // already expired and would render as "창 만료" forever.
        let samples = series([
            (minutesAgo: 1_000, value: 90),
            (minutesAgo: 995, value: 0),
            (minutesAgo: 990, value: 5),
        ], now: base)

        XCTAssertNil(ClaudeSource.estimateReset(samples: samples, key: "fh",
                                               windowLength: 5 * 3600, now: base))
    }

    func testEstimatesAreMarkedAsEstimates() throws {
        let now = base
        let entries: [[String: Any]] = [
            (120.0, 80.0), (115, 0), (100, 4), (5, 22),
        ].map { pair in
            ["t": now.addingTimeInterval(-pair.0 * 60).timeIntervalSince1970 * 1000,
             "u": ["fh": pair.1]]
        }
        let data = try JSONSerialization.data(withJSONObject: ["samples": entries])
        let usage = ClaudeSource.parse(data: data, now: now)
        let window = try XCTUnwrap(usage.windows.first)
        XCTAssertNotNil(window.resetsAt)
        XCTAssertTrue(window.resetIsEstimate, "파생된 시각은 반드시 추정으로 표시되어야 한다")
    }
}

final class TailReaderTests: XCTestCase {
    private func writeFile(_ lines: [String]) throws -> URL {
        let url = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("tail-\(UUID().uuidString).jsonl")
        try lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    func testFindsTheLastMatchingLine() throws {
        let url = try writeFile(["a rate_limits 1", "noise", "a rate_limits 2", "trailing noise"])
        defer { try? FileManager.default.removeItem(at: url) }
        XCTAssertEqual(TailReader.lastLine(containing: "rate_limits", in: url), "a rate_limits 2")
    }

    func testReturnsNilWhenAbsent() throws {
        let url = try writeFile(["nothing", "here"])
        defer { try? FileManager.default.removeItem(at: url) }
        XCTAssertNil(TailReader.lastLine(containing: "rate_limits", in: url))
    }

    /// The match must be found even when the needle straddles a chunk boundary,
    /// which is the whole risk of reading backwards in chunks.
    func testFindsMatchesAcrossChunkBoundaries() throws {
        var lines = (0..<400).map { "filler line \($0) " + String(repeating: "x", count: 200) }
        lines.insert("payload rate_limits marker", at: 3)
        let url = try writeFile(lines)
        defer { try? FileManager.default.removeItem(at: url) }

        for chunk in [8, 17, 64, 977, 4096] {
            XCTAssertEqual(TailReader.lastLine(containing: "rate_limits", in: url, chunkSize: chunk),
                           "payload rate_limits marker",
                           "chunkSize \(chunk)에서 실패")
        }
    }

    func testHonoursTheScanLimit() throws {
        let lines = ["rate_limits at the very top"] + (0..<200).map { "filler \($0)" }
        let url = try writeFile(lines)
        defer { try? FileManager.default.removeItem(at: url) }
        // A tiny budget must give up rather than walk the whole file.
        XCTAssertNil(TailReader.lastLine(containing: "rate_limits", in: url, scanLimit: 64))
        XCTAssertNotNil(TailReader.lastLine(containing: "rate_limits", in: url))
    }

    func testEmptyAndMissingFilesAreSafe() throws {
        let url = try writeFile([])
        defer { try? FileManager.default.removeItem(at: url) }
        XCTAssertNil(TailReader.lastLine(containing: "x", in: url))
        XCTAssertNil(TailReader.lastLine(containing: "x",
                                        in: URL(fileURLWithPath: "/tmp/missing-\(UUID().uuidString)")))
    }
}
