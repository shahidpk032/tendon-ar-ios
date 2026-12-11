import Foundation

/// App-private copies of drawings received from WhatsApp, Mail, Files or the picker (newest first, max 30).
struct DrawingStore {
    static let max = 30
    let dir: URL

    init(dir: URL) {
        self.dir = dir
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    /// Application Support/drawings (hidden from the Files app, kept across launches).
    static func standard() -> DrawingStore {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return DrawingStore(dir: base.appendingPathComponent("drawings", isDirectory: true))
    }

    static func safeName(_ name: String) -> String {
        let raw = DxfImport.fileNameOf(name) ?? "drawing.dxf"
        var out = ""
        var lastUnderscore = false
        for ch in raw.unicodeScalars {
            let ok = (ch >= "A" && ch <= "Z") || (ch >= "a" && ch <= "z") || (ch >= "0" && ch <= "9") || ch == "." || ch == "_" || ch == "-"
            if ok { out.unicodeScalars.append(ch); lastUnderscore = false }
            else if !lastUnderscore { out += "_"; lastUnderscore = true }
        }
        var base = out.trimmingCharacters(in: CharacterSet(charactersIn: "_"))
        if base.isEmpty { base = "drawing.dxf" }
        return base.lowercased().hasSuffix(".dxf") ? base : base + ".dxf"
    }

    func uniqueFile(_ name: String) -> URL {
        let safe = DrawingStore.safeName(name)
        let fm = FileManager.default
        let dest = dir.appendingPathComponent(safe)
        if !fm.fileExists(atPath: dest.path) { return dest }
        let stem = (safe as NSString).deletingPathExtension
        let ext = (safe as NSString).pathExtension.isEmpty ? "dxf" : (safe as NSString).pathExtension
        var i = 2
        while true {
            let f = dir.appendingPathComponent("\(stem)_\(i).\(ext)")
            if !fm.fileExists(atPath: f.path) { return f }
            i += 1
        }
    }

    @discardableResult
    func save(_ displayName: String, _ data: Data) throws -> URL {
        let f = uniqueFile(displayName)
        try data.write(to: f, options: .atomic)
        prune()
        return f
    }

    /// Newest first.
    func list() -> [URL] {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey]) else { return [] }
        func date(_ u: URL) -> Date { (try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast }
        return items.filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }
            .sorted { date($0) > date($1) }
    }

    func prune() {
        let files = list()
        if files.count > DrawingStore.max {
            for f in files.dropFirst(DrawingStore.max) { try? FileManager.default.removeItem(at: f) }
        }
    }
}
