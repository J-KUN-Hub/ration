import Foundation

/// One usage sample from `plan-usage-history.json`.
public struct ClaudeSample: Sendable, Equatable {
    public var time: Date
    /// Raw keys as written by the desktop app: `fh` = 5-hour, `sd` = 7-day.
    public var values: [String: Double]

    public init(time: Date, values: [String: Double]) {
        self.time = time
        self.values = values
    }
}

/// Reads Claude subscription limits from the desktop app's local history.
///
/// `~/Library/Application Support/Claude/plan-usage-history.json` gets a sample
/// appended every ~5 minutes carrying `u.fh` (5-hour used %) and `u.sd` (7-day
/// used %). Chosen over the statusLine hook, which only renders inside the
/// terminal TUI and so never fires for a desktop-app user. No credentials.
///
/// Samples carry no reset timestamp, so reset times are DERIVED and labelled 약.
public struct ClaudeSource: Sendable {
    public static let historyPath = "~/Library/Application Support/Claude/plan-usage-history.json"

    /// Window definitions, keyed by the abbreviations the desktop app writes.
    public static let windows: [(key: String, minutes: Int)] = [
        ("fh", 300),
        ("sd", 10080),
    ]

    private let url: URL

    public init(url: URL? = nil) {
        self.url = url ?? URL(fileURLWithPath: NSString(string: Self.historyPath).expandingTildeInPath)
    }

    public struct Fingerprint: Sendable, Equatable {
        public var modified: Date
        public var size: Int64
    }

    public struct Result: Sendable {
        public var usage: ProviderUsage
        public var fingerprint: Fingerprint?
    }

    public func read(now: Date = Date(), unchangedSince: Fingerprint? = nil) -> Result? {
        let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
        let fingerprint = (values?.contentModificationDate).map {
            Fingerprint(modified: $0, size: Int64(values?.fileSize ?? 0))
        }
        if let unchangedSince, let fingerprint, fingerprint == unchangedSince { return nil }

        guard let data = try? Data(contentsOf: url) else {
            // No history file means the Claude desktop app has not written usage
            // here, which for most people means they do not use it at all.
            return Result(usage: ProviderUsage(provider: .claude,
                                               error: "Claude 사용 기록 없음",
                                               sourceExists: false),
                          fingerprint: nil)
        }
        return Result(usage: Self.parse(data: data, now: now), fingerprint: fingerprint)
    }

    /// Exposed for tests: history bytes in, validated snapshot out.
    public static func parse(data: Data, now: Date = Date()) -> ProviderUsage {
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let raw = object["samples"] as? [[String: Any]] else {
            return ProviderUsage(provider: .claude, error: "Claude 사용량 파일 형식 불일치")
        }

        let samples = self.samples(from: raw)
        guard let latest = samples.last else {
            return ProviderUsage(provider: .claude, error: "사용량 샘플 없음")
        }

        var usage = ProviderUsage(provider: .claude)
        usage.sampledAt = latest.time

        for window in windows {
            guard let rawPercent = latest.values[window.key] else { continue }
            guard let percent = Sanity.percent(rawPercent) else {
                return ProviderUsage(provider: .claude, error: "Claude가 비정상 사용량 값을 기록함")
            }
            let length = TimeInterval(window.minutes * 60)
            // Keep the raw boundary even after it becomes old. A post-boundary
            // sample can repeat the previous 100% value without confirming a
            // rollover; only a real counter drop starts a new window.
            let reset = estimateResetBoundary(samples: samples,
                                              key: window.key,
                                              windowLength: length)
            usage.windows.append(UsageWindow(kind: .minutes(window.minutes),
                                             usedPercent: percent,
                                             resetsAt: reset,
                                             resetIsEstimate: reset != nil,
                                             awaitingResetConfirmation: reset.map { $0 <= now } ?? false))
        }

        if usage.windows.isEmpty { usage.error = "한도 정보 없음 (구독 계정만 제공)" }
        return usage
    }

    /// Normalises and time-sorts raw entries. The file is append-ordered in
    /// practice, but the estimator's correctness depends on ordering, so it is
    /// enforced here rather than assumed.
    public static func samples(from raw: [[String: Any]]) -> [ClaudeSample] {
        raw.compactMap { entry -> ClaudeSample? in
            guard let millis = (entry["t"] as? NSNumber)?.doubleValue, millis > 0,
                  let bucket = entry["u"] as? [String: Any] else { return nil }
            // Only non-numbers are dropped here. Range checking belongs to the
            // sample that is actually displayed: silently discarding an
            // out-of-range value would hide a whole window from the UI instead of
            // reporting that the file cannot be trusted.
            var values: [String: Double] = [:]
            for (key, value) in bucket {
                guard let number = (value as? NSNumber)?.doubleValue, number.isFinite else { continue }
                values[key] = number
            }
            guard !values.isEmpty else { return nil }
            return ClaudeSample(time: Date(timeIntervalSince1970: millis / 1000), values: values)
        }
        .sorted { $0.time < $1.time }
    }

    /// Derives when a window resets. The file records no reset time, but the
    /// history gives it away: the counter drops to 0, then the window's clock
    /// starts at the FIRST USE after that, running for a fixed length.
    ///
    /// Anchoring on first use rather than on the drop itself matters a lot.
    /// Backtested over 15 recorded 5-hour rollovers, first-use was off by at most
    /// 9 minutes, while anchoring on the drop was off by up to 638 minutes —
    /// because a window that sits idle after rolling has not started its clock yet.
    ///
    /// Returns nil when the history cannot pin the window open within `tolerance`
    /// (e.g. the app was closed across the rollover). A vague guess is worse than
    /// admitting we do not know.
    public static func estimateReset(samples: [ClaudeSample],
                                    key: String,
                                    windowLength: TimeInterval,
                                    now: Date = Date()) -> Date? {
        guard let estimate = estimateResetBoundary(samples: samples,
                                                    key: key,
                                                    windowLength: windowLength) else { return nil }
        // Public callers only need an actionable deadline. Parsing keeps an
        // older boundary separately so the UI can mark its percentage unknown
        // until a real counter drop confirms the next window.
        guard estimate.timeIntervalSince(now) > -windowLength else { return nil }
        return estimate
    }

    /// Raw inferred boundary for display reconciliation. Unlike
    /// `estimateReset`, this intentionally survives after it passes: Claude can
    /// append a fresh timestamp carrying the previous 100% value, which is not
    /// evidence that the quota failed to reset. A real usage drop is the only
    /// confirmation that starts a new window.
    private static func estimateResetBoundary(samples: [ClaudeSample],
                                              key: String,
                                              windowLength: TimeInterval) -> Date? {
        let series = samples.filter { $0.values[key] != nil }
        guard series.count >= 2 else { return nil }

        // Walk back to the most recent drop — that is this window opening.
        var resetIndex: Int?
        for i in stride(from: series.count - 1, to: 0, by: -1) {
            if series[i].values[key]! < series[i - 1].values[key]! - 2 { resetIndex = i; break }
        }
        guard let resetIndex else { return nil }

        // The window's clock starts when usage actually begins, which may be a
        // few samples after the counter zeroes out.
        var openIndex = resetIndex
        while openIndex < series.count, series[openIndex].values[key]! == 0 { openIndex += 1 }
        guard openIndex < series.count, openIndex > 0 else { return nil }

        // Bracket the true open time between the last idle sample and the first
        // busy one. Tolerance scales with the window: 30 minutes of slop is
        // negligible for a 7-day window but significant for a 5-hour one.
        let earliest = series[openIndex - 1].time
        let latest = series[openIndex].time
        let tolerance = max(20 * 60, windowLength / 60)
        guard latest.timeIntervalSince(earliest) <= tolerance else { return nil }

        return latest.addingTimeInterval(windowLength)
    }
}
