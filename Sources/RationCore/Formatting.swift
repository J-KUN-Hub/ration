import Foundation

public func fmtPercent(_ value: Double) -> String { String(format: "%.0f%%", value) }

/// Formatters are expensive to build and were previously constructed on every
/// row render. One instance each, guarded by the main actor's single-thread
/// guarantee via a lock-free `nonisolated(unsafe)` cache is still risky, so use
/// a lock: formatting is called from view bodies and from alert text alike.
private let formatterLock = NSLock()
nonisolated(unsafe) private var sameDayFormatter: DateFormatter?
nonisolated(unsafe) private var otherDayFormatter: DateFormatter?

private func clockFormatter(sameDay: Bool) -> DateFormatter {
    formatterLock.lock()
    defer { formatterLock.unlock() }
    if sameDay {
        if let sameDayFormatter { return sameDayFormatter }
        let f = DateFormatter()
        f.locale = Locale(identifier: "ko_KR")
        f.dateFormat = "HH:mm"
        sameDayFormatter = f
        return f
    }
    if let otherDayFormatter { return otherDayFormatter }
    let f = DateFormatter()
    f.locale = Locale(identifier: "ko_KR")
    f.dateFormat = "M/d HH:mm"
    otherDayFormatter = f
    return f
}

/// "20:48 초기화 (3시간 12분 후)" — the wall-clock time plus how far off it is.
/// `estimate` prefixes 약 so a derived time never reads as reported fact.
public func fmtReset(_ date: Date?, estimate: Bool = false, now: Date = Date()) -> String? {
    guard let date else { return nil }
    let prefix = estimate ? "약 " : ""
    let sameDay = Calendar.current.isDate(date, inSameDayAs: now)
    let clock = clockFormatter(sameDay: sameDay).string(from: date)

    let seconds = date.timeIntervalSince(now)
    if seconds <= 0 { return "\(prefix)\(clock) 창 만료 · 다음 사용 시 초기화" }
    let hours = Int(seconds) / 3600
    let minutes = (Int(seconds) % 3600) / 60
    let away: String
    if hours >= 24 { away = "\(hours / 24)일 \(hours % 24)시간 후" }
    else if hours > 0 { away = "\(hours)시간 \(minutes)분 후" }
    else { away = "\(minutes)분 후" }
    return "\(prefix)\(clock) 초기화 (\(away))"
}

public func fmtAge(_ date: Date?, now: Date = Date()) -> String {
    guard let date else { return "알 수 없음" }
    let seconds = Int(now.timeIntervalSince(date))
    if seconds < 0 { return "방금" }
    if seconds < 90 { return "방금" }
    if seconds < 3600 { return "\(seconds / 60)분 전" }
    if seconds < 86400 { return "\(seconds / 3600)시간 전" }
    return "\(seconds / 86400)일 전"
}
