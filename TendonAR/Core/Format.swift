import Foundation

private let posix = Locale(identifier: "en_US_POSIX")

extension Double {
    /// "%.0f" like the Android app.
    var f0: String { String(format: "%.0f", locale: posix, self) }
    var f2: String { String(format: "%.2f", locale: posix, self) }
}

enum Stamp {
    static func file(_ d: Date = Date()) -> String { fmt("yyyyMMdd_HHmmss").string(from: d) }
    /// For reports and photos: always has the year, like "27 Dec 2026, 18:30".
    static func dateTime(_ d: Date) -> String { fmt("d MMM yyyy, HH:mm").string(from: d) }
    /// For lists: "Today, 07:05", "Yesterday, 23:50", "3 Mar" or "30 Dec 2026".
    static func recent(_ d: Date, now: Date = Date()) -> String {
        let cal = Calendar(identifier: .gregorian)
        let time = fmt("HH:mm").string(from: d)
        if cal.isDate(d, inSameDayAs: now) { return "Today, \(time)" }
        if let y = cal.date(byAdding: .day, value: -1, to: now), cal.isDate(d, inSameDayAs: y) { return "Yesterday, \(time)" }
        let sameYear = cal.component(.year, from: d) == cal.component(.year, from: now)
        return fmt(sameYear ? "d MMM" : "d MMM yyyy").string(from: d)
    }
    private static func fmt(_ p: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = posix
        f.dateFormat = p
        return f
    }
}

/// Status as shown to people; the st constants stay as they are for the logic.
func statusWord(_ status: String) -> String {
    switch status {
    case Project.stClear: return "Clear"
    case Project.stKeep: return "Keep out"
    case Project.stOn: return "On duct"
    default: return "No data"
    }
}
