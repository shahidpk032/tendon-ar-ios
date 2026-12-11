import Foundation

private let posix = Locale(identifier: "en_US_POSIX")

extension Double {
    /// "%.0f" like the Android app.
    var f0: String { String(format: "%.0f", locale: posix, self) }
    var f2: String { String(format: "%.2f", locale: posix, self) }
}

enum Stamp {
    static func file(_ d: Date = Date()) -> String { fmt("yyyyMMdd_HHmmss").string(from: d) }
    static func dateTime(_ d: Date) -> String { fmt("dd-MMM-yyyy HH:mm").string(from: d) }
    private static func fmt(_ p: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = posix
        f.dateFormat = p
        return f
    }
}
