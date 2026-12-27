import Foundation

/// Tendon plan line, coordinates in mm.
struct Tendon {
    let dir: Character
    let no: Int
    let layer: String
    let pts: [Double]
    var label: String { "\(dir)-\(no)" }
}

/// Profile height text (RAM control point value, mm above soffit), position in mm.
struct Profile {
    let dir: Character
    let x: Double
    let y: Double
    let value: Double
}

struct Nearest {
    let tendon: Tendon
    let centreDist: Double
    let fx: Double
    let fy: Double
}

struct Reading {
    let x: Double
    let y: Double
    let near: Nearest?
    let clear: Double
    let status: String
    let prof: Profile?
    let profDist: Double
}

struct Mark {
    let no: Int
    let x: Double
    let y: Double
    let clear: Double
    let status: String
    let nearest: String
    let profile: String
    let time: Date
}

/// The loaded job (drawings, settings, reference points, checked points). Ported from Project.kt.
/// Coordinates are drawing mm, y up.
final class Project {
    static let shared = Project()

    static let stClear = "CLEAR"
    static let stKeep = "KEEP OUT"
    static let stOn = "ON DUCT"
    static let stNone = "NO DATA"

    var rawX: RawDxf?
    var rawY: RawDxf?
    var rawGa: RawDxf?
    var layersX = Set<String>()
    var layersY = Set<String>()

    /// 0 = auto, 1 = mm, 2 = m
    var unitMode = 0

    private(set) var tendons: [Tendon] = []
    private(set) var profiles: [Profile] = []
    private(set) var refPolys: [[Double]] = []

    var ductW = 75.0
    var clearance = 100.0
    var slabT = 0.0
    var projectName = ""
    var level = ""

    var refA: (Double, Double)?
    var refB: (Double, Double)?
    var alignNote = ""

    private var marks: [Mark] = []
    private let lock = NSLock()

    init() {}

    private static let profileRegex = try! NSRegularExpression(
        pattern: "^(?:CL\\s*)?(\\d{2,3}(?:\\.\\d+)?)\\*?$", options: [.caseInsensitive])
    private static let skipWords = ["text", "dim", "title", "border", "frame", "note", "label", "anno"]

    func defaultLayers(_ raw: RawDxf) -> Set<String> {
        // RAM Concept tendon exports also contain "Element" slab outlines.
        // If any layer name looks like a tendon layer, use only those.
        let tendon = Set(raw.layers.filter { $0.range(of: "tendon", options: .caseInsensitive) != nil })
        if !tendon.isEmpty { return tendon }
        let s = Set(raw.layers.filter { l in
            let low = l.lowercased()
            return !Project.skipWords.contains { low.contains($0) }
        })
        return s.isEmpty ? Set(raw.layers) : s
    }

    func factorOf(_ raw: RawDxf) -> Double {
        switch unitMode {
        case 1: return 1.0
        case 2: return 1000.0
        default: return raw.autoFactor()
        }
    }

    func unitName(_ f: Double) -> String {
        switch f {
        case 1.0: return "mm"
        case 10.0: return "cm"
        case 1000.0: return "m"
        case 25.4: return "in"
        case 304.8: return "ft"
        default: return "x\(f)"
        }
    }

    func rebuild() {
        var list: [Tendon] = []
        var prof: [Profile] = []

        func addFile(_ raw: RawDxf?, _ dir: Character, _ layers: Set<String>) {
            guard let raw = raw else { return }
            let f = factorOf(raw)
            var n = 0
            for p in raw.polys {
                if !layers.contains(p.layer) || p.pts.count < 4 { continue }
                n += 1
                list.append(Tendon(dir: dir, no: n, layer: p.layer, pts: p.pts.map { $0 * f }))
            }
            for t in raw.texts {
                let s = t.text.trimmingCharacters(in: .whitespaces)
                let r = NSRange(s.startIndex..., in: s)
                guard let m = Project.profileRegex.firstMatch(in: s, range: r),
                      let gr = Range(m.range(at: 1), in: s),
                      let v = Double(s[gr]) else { continue }
                prof.append(Profile(dir: dir, x: t.x * f, y: t.y * f, value: v))
            }
        }

        addFile(rawX, "X", layersX)
        addFile(rawY, "Y", layersY)
        tendons = list
        profiles = prof

        var refs: [[Double]] = []
        if let g = rawGa {
            let f = factorOf(g)
            for p in g.polys {
                var a = p.pts.map { $0 * f }
                if p.closed && a.count >= 6 { a.append(a[0]); a.append(a[1]) }
                refs.append(a)
            }
        }
        refPolys = refs
    }

    func count(_ dir: Character) -> Int { tendons.reduce(0) { $0 + ($1.dir == dir ? 1 : 0) } }

    /// RAM Concept draws a tiny marker at 0,0 in every export. Fitting to it squeezes the plan into a corner.
    private func isOriginMarker(_ p: [Double]) -> Bool { p.allSatisfy { $0 > -20 && $0 < 20 } }

    /// minX, minY, maxX, maxY over tendons and reference geometry, or nil when empty. Used for fitting only.
    func bounds() -> [Double]? {
        var minX = Double.greatestFiniteMagnitude, minY = Double.greatestFiniteMagnitude
        var maxX = -Double.greatestFiniteMagnitude, maxY = -Double.greatestFiniteMagnitude
        func scan(_ p: [Double]) {
            var i = 0
            while i + 1 < p.count {
                minX = min(minX, p[i]); maxX = max(maxX, p[i])
                minY = min(minY, p[i + 1]); maxY = max(maxY, p[i + 1])
                i += 2
            }
        }
        for t in tendons where !isOriginMarker(t.pts) { scan(t.pts) }
        for r in refPolys where !isOriginMarker(r) { scan(r) }
        if minX == Double.greatestFiniteMagnitude { return nil }
        return [minX, minY, maxX, maxY]
    }

    func abDistance() -> Double {
        guard let a = refA, let b = refB else { return 0.0 }
        return hypot(b.0 - a.0, b.1 - a.1)
    }

    func nearest(_ x: Double, _ y: Double) -> Nearest? {
        var best: Nearest?
        var bd = Double.greatestFiniteMagnitude
        for t in tendons {
            let p = t.pts
            var i = 0
            while i + 3 < p.count {
                let x1 = p[i], y1 = p[i + 1], x2 = p[i + 2], y2 = p[i + 3]
                let dx = x2 - x1, dy = y2 - y1
                let l2 = dx * dx + dy * dy
                var u = l2 > 0 ? ((x - x1) * dx + (y - y1) * dy) / l2 : 0.0
                u = min(max(u, 0.0), 1.0)
                let fx = x1 + u * dx, fy = y1 + u * dy
                let d = hypot(x - fx, y - fy)
                if d < bd { bd = d; best = Nearest(tendon: t, centreDist: d, fx: fx, fy: fy) }
                i += 2
            }
        }
        return best
    }

    func status(_ clear: Double) -> String {
        if clear < 0 { return Project.stOn }
        if clear < clearance { return Project.stKeep }
        return Project.stClear
    }

    func read(_ x: Double, _ y: Double) -> Reading {
        guard let n = nearest(x, y) else {
            return Reading(x: x, y: y, near: nil, clear: .nan, status: Project.stNone, prof: nil, profDist: 0.0)
        }
        let clear = n.centreDist - ductW / 2.0
        var bp: Profile?
        var bd = 1500.0
        for p in profiles where p.dir == n.tendon.dir {
            let d = hypot(p.x - n.fx, p.y - n.fy)
            if d < bd { bd = d; bp = p }
        }
        return Reading(x: x, y: y, near: n, clear: clear, status: status(clear), prof: bp, profDist: bd)
    }

    func profileText(_ r: Reading) -> String {
        guard let p = r.prof else { return "-" }
        var s = "\(p.value.f0) above soffit"
        if slabT > 0 { s += " / \((slabT - p.value).f0) below top" }
        return s
    }

    @discardableResult
    func addMark(_ r: Reading) -> Mark {
        lock.lock(); defer { lock.unlock() }
        let m = Mark(no: marks.count + 1, x: r.x, y: r.y, clear: r.clear, status: r.status,
                     nearest: r.near?.tendon.label ?? "-", profile: profileText(r), time: Date())
        marks.append(m)
        return m
    }

    func marksCopy() -> [Mark] {
        lock.lock(); defer { lock.unlock() }
        return marks
    }

    var markCount: Int { lock.lock(); defer { lock.unlock() }; return marks.count }

    func clearMarks() {
        lock.lock(); defer { lock.unlock() }
        marks.removeAll()
    }

    /// Resets everything (used by tests).
    func reset() {
        rawX = nil; rawY = nil; rawGa = nil
        layersX.removeAll(); layersY.removeAll()
        unitMode = 0
        refA = nil; refB = nil; alignNote = ""
        ductW = 75; clearance = 100; slabT = 0
        clearMarks()
        rebuild()
    }
}
