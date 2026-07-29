import Foundation

/// Reads Codex subscription limits out of local session rollouts.
///
/// `~/.codex/sessions/**/*.jsonl` carries `token_count` events whose payload
/// holds `rate_limits`: `used_percent`, `window_minutes`, `resets_at`. Windows
/// are NOT fixed — OpenAI retired the 5-hour window and `primary` became the
/// 7-day one — so every window is labelled from its own `window_minutes`
/// instead of from its position in the payload.
///
/// No credentials are read. Nothing leaves the machine.
public struct CodexSource: Sendable {
    public static let sessionsPath = "~/.codex/sessions"
    /// Only sessions touched recently can hold a current snapshot.
    public static let recencyWindow: TimeInterval = 14 * 86_400
    /// How many recent rollouts to try before giving up.
    public static let candidateLimit = 12

    private let root: URL

    public init(root: URL? = nil) {
        self.root = root ?? URL(fileURLWithPath: NSString(string: Self.sessionsPath).expandingTildeInPath)
    }

    /// Identity of the file we last parsed, so an unchanged file costs one stat
    /// instead of a full parse.
    public struct Fingerprint: Sendable, Equatable {
        public var path: String
        public var modified: Date
        public var size: Int64
    }

    public struct Result: Sendable {
        public var usage: ProviderUsage
        public var fingerprint: Fingerprint?
    }

    /// - Parameter unchangedSince: fingerprint from the previous read. When the
    ///   newest candidate still matches it, `usage` is nil and the caller keeps
    ///   what it already had.
    /// True when `~/.codex/sessions` exists, i.e. Codex has run on this machine.
    public var sourceExists: Bool {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: root.path, isDirectory: &isDirectory) else { return false }
        return isDirectory.boolValue
    }

    public func read(now: Date = Date(), unchangedSince: Fingerprint? = nil) -> Result? {
        let installed = sourceExists
        let candidates = installed ? recentSessions(now: now) : []
        guard !candidates.isEmpty else {
            // Distinguish "Codex is not on this machine" from "Codex is here but
            // has not run recently". Only the second one is a problem to report.
            let message = installed
                ? "최근 \(Int(Self.recencyWindow / 86_400))일 Codex 세션 없음"
                : "Codex 사용 기록 없음"
            return Result(usage: ProviderUsage(provider: .codex, error: message, sourceExists: installed),
                          fingerprint: nil)
        }
        if let unchangedSince, let newest = candidates.first,
           newest.fingerprint == unchangedSince {
            return nil
        }

        for candidate in candidates {
            guard let line = TailReader.lastLine(containing: "rate_limits", in: candidate.url) else { continue }
            var usage = parse(line: line, now: now)
            usage.sampledAt = candidate.fingerprint.modified
            return Result(usage: usage, fingerprint: candidate.fingerprint)
        }
        return Result(usage: ProviderUsage(provider: .codex, error: "최근 세션에 한도 정보 없음"),
                      fingerprint: candidates.first?.fingerprint)
    }

    // MARK: Parsing

    /// Exposed for tests: turns one JSONL line into a validated snapshot.
    public func parse(line: String, now: Date = Date()) -> ProviderUsage {
        guard let data = line.data(using: .utf8),
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let payload = object["payload"] as? [String: Any],
              let limits = payload["rate_limits"] as? [String: Any] else {
            return ProviderUsage(provider: .codex, error: "Codex 사용량 파싱 실패")
        }

        var usage = ProviderUsage(provider: .codex)
        usage.detectedPlan = codexPlanName(limits["plan_type"] as? String)
        if let credits = limits["credits"] as? [String: Any] {
            if (credits["unlimited"] as? Bool) == true {
                usage.creditBalance = "무제한"
            } else if let balance = credits["balance"] as? String, !balance.isEmpty {
                usage.creditBalance = balance
            }
        }

        // Read every window Codex reports rather than assuming primary = 5h.
        for key in ["primary", "secondary", "individual_limit"] {
            guard let window = limits[key] as? [String: Any] else { continue }
            let rawPercent = (window["used_percent"] as? NSNumber)?.doubleValue
            guard rawPercent != nil else { continue }
            guard let percent = Sanity.percent(rawPercent) else {
                // An out-of-range percentage means the payload cannot be trusted
                // at all; a partially believed snapshot is worse than none.
                return ProviderUsage(provider: .codex, error: "Codex가 비정상 사용량 값을 보고함")
            }
            let kind: WindowKind
            if let minutes = Sanity.minutes((window["window_minutes"] as? NSNumber)?.doubleValue) {
                kind = .minutes(minutes)
            } else if let name = window["window_name"] as? String, !name.isEmpty {
                kind = .named(name)
            } else {
                kind = .named("기타 한도")
            }
            let reset = Sanity.reset(epochSeconds: (window["resets_at"] as? NSNumber)?.doubleValue, now: now)
            usage.windows.append(UsageWindow(kind: kind, usedPercent: percent, resetsAt: reset))
        }

        if usage.windows.isEmpty { usage.error = "Codex가 보고한 한도 없음" }
        return usage
    }

    // MARK: File discovery

    private struct Candidate {
        var url: URL
        var fingerprint: Fingerprint
    }

    /// Newest-first rollouts modified inside `recencyWindow`.
    private func recentSessions(now: Date) -> [Candidate] {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey]
        guard let walker = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { return [] }

        var found: [Candidate] = []
        for case let url as URL in walker {
            guard url.pathExtension == "jsonl",
                  let values = try? url.resourceValues(forKeys: Set(keys)),
                  values.isRegularFile == true,
                  let modified = values.contentModificationDate,
                  now.timeIntervalSince(modified) <= Self.recencyWindow else { continue }
            found.append(Candidate(url: url,
                                   fingerprint: Fingerprint(path: url.path,
                                                            modified: modified,
                                                            size: Int64(values.fileSize ?? 0))))
        }
        found.sort { $0.fingerprint.modified > $1.fingerprint.modified }
        return Array(found.prefix(Self.candidateLimit))
    }
}
