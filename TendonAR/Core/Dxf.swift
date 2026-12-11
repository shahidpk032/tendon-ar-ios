import Foundation

/// One linear entity (LINE / LWPOLYLINE / POLYLINE / CIRCLE / ARC / SPLINE / INSERT) in raw drawing units.
/// `pts` is a flat array x0, y0, x1, y1, ...
struct RawPoly {
    let layer: String
    let pts: [Double]
    let closed: Bool
}

/// One TEXT / MTEXT entity in raw drawing units.
struct RawText {
    let layer: String
    let x: Double
    let y: Double
    let text: String
}

struct DxfError: Error, LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

final class RawDxf {
    let name: String
    let polys: [RawPoly]
    let texts: [RawText]
    let insUnits: Int
    let layers: [String]

    init(name: String, polys: [RawPoly], texts: [RawText], insUnits: Int) {
        self.name = name
        self.polys = polys
        self.texts = texts
        self.insUnits = insUnits
        self.layers = Array(Set(polys.map { $0.layer })).sorted()
    }

    func count(_ layer: String) -> Int { polys.reduce(0) { $0 + ($1.layer == layer ? 1 : 0) } }

    /// Factor raw units -> mm. Header $INSUNITS first, else judged from plan extent.
    func autoFactor() -> Double {
        switch insUnits {
        case 1: return 25.4
        case 2: return 304.8
        case 4: return 1.0
        case 5: return 10.0
        case 6: return 1000.0
        default:
            let e = extent()
            return (e > 0.0 && e < 2000.0) ? 1000.0 : 1.0
        }
    }

    private func extent() -> Double {
        var minX = Double.greatestFiniteMagnitude, minY = Double.greatestFiniteMagnitude
        var maxX = -Double.greatestFiniteMagnitude, maxY = -Double.greatestFiniteMagnitude
        for p in polys {
            var i = 0
            while i + 1 < p.pts.count {
                let x = p.pts[i], y = p.pts[i + 1]
                if x < minX { minX = x }; if x > maxX { maxX = x }
                if y < minY { minY = y }; if y > maxY { maxY = y }
                i += 2
            }
        }
        if minX == Double.greatestFiniteMagnitude { return 0.0 }
        return max(maxX - minX, maxY - minY)
    }
}

/// ASCII DXF reader (R12–R2018), ported from the Android app (Dxf.kt).
/// Reads the HEADER, BLOCKS and ENTITIES sections. Handles CRLF, blank group values, leading spaces on
/// group codes, UTF-8 / UTF-16 / Windows-1252, LWPOLYLINE / POLYLINE / LINE / ARC / CIRCLE / SPLINE,
/// TEXT / MTEXT and INSERT of BLOCKs (with scale, rotation and arrays). Binary DXF is rejected clearly.
/// Works for AutoCAD, BricsCAD, ZWCAD, Revit and RAM Concept exports.
enum DxfReader {

    static let binaryMagic: [UInt8] = Array("AutoCAD Binary DXF".utf8)
    static let binaryMessage = "this is a binary DXF. In RAM Concept or AutoCAD, export an ASCII / text DXF and try again."

    static func isBinaryDxf(_ bytes: [UInt8]) -> Bool {
        if bytes.count < binaryMagic.count { return false }
        for i in 0..<binaryMagic.count where bytes[i] != binaryMagic[i] { return false }
        return true
    }

    static func isBinaryDxf(_ data: Data) -> Bool { isBinaryDxf(Array(data.prefix(binaryMagic.count))) }

    /// UTF-16 (BOM), UTF-8 (optional BOM, strict) else Windows-1252.
    static func decodeText(_ data: Data) -> String {
        let b = [UInt8](data.prefix(3))
        if b.count >= 2 && b[0] == 0xFF && b[1] == 0xFE {
            return String(data: data.dropFirst(2), encoding: .utf16LittleEndian) ?? ""
        }
        if b.count >= 2 && b[0] == 0xFE && b[1] == 0xFF {
            return String(data: data.dropFirst(2), encoding: .utf16BigEndian) ?? ""
        }
        let slice = (b.count >= 3 && b[0] == 0xEF && b[1] == 0xBB && b[2] == 0xBF) ? data.dropFirst(3) : data[...]
        if let s = String(data: Data(slice), encoding: .utf8) { return s }
        return decodeWindows1252(slice)
    }

    /// Windows-1252 decoder written out by hand so it behaves the same on every platform.
    private static let cp1252High: [UInt32] = [
        0x20AC, 0x81, 0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021, 0x02C6, 0x2030, 0x0160, 0x2039, 0x0152, 0x8D, 0x017D, 0x8F,
        0x90, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014, 0x02DC, 0x2122, 0x0161, 0x203A, 0x0153, 0x9D, 0x017E, 0x0178
    ]

    static func decodeWindows1252<S: Sequence>(_ bytes: S) -> String where S.Element == UInt8 {
        var out = String.UnicodeScalarView()
        for b in bytes {
            let v: UInt32 = (b >= 0x80 && b <= 0x9F) ? cp1252High[Int(b) - 0x80] : UInt32(b)
            if let u = Unicode.Scalar(v) { out.append(u) }
        }
        return String(out)
    }

    static func read(name: String, data: Data) throws -> RawDxf {
        if data.isEmpty { throw DxfError("the file was empty") }
        if isBinaryDxf(data) { throw DxfError(binaryMessage) }
        return readText(name: name, text: decodeText(data))
    }

    static func read(name: String, text: String) throws -> RawDxf {
        if text.isEmpty { throw DxfError("the file was empty") }
        if text.hasPrefix("AutoCAD Binary DXF") { throw DxfError(binaryMessage) }
        return readText(name: name, text: text)
    }

    // MARK: - parsing

    private final class Ent {
        var type = ""
        var codes: [Int] = []
        var vals: [String] = []

        func str(_ c: Int, _ d: String = "") -> String {
            if let i = codes.firstIndex(of: c) { return vals[i] }
            return d
        }
        func num(_ c: Int) -> Double { Double(str(c, "0")) ?? 0.0 }
        func int(_ c: Int) -> Int { Int(str(c, "0")) ?? Int(Double(str(c, "0")) ?? 0) }
        func clear() { type = ""; codes.removeAll(keepingCapacity: true); vals.removeAll(keepingCapacity: true) }
    }

    private final class BlockDef {
        let baseX: Double, baseY: Double
        var polys: [RawPoly] = []
        var texts: [RawText] = []
        init(_ x: Double, _ y: Double) { baseX = x; baseY = y }
    }

    /// Splits on CR, LF or CRLF (works on UTF-8 bytes so "\r\n" is never treated as one character).
    static func splitLines(_ text: String) -> [String] {
        let u = Array(text.utf8)
        var out: [String] = []
        out.reserveCapacity(u.count / 6)
        var i = 0
        let n = u.count
        while i < n {
            let start = i
            while i < n && u[i] != 10 && u[i] != 13 { i += 1 }
            out.append(String(decoding: u[start..<i], as: UTF8.self))
            if i < n && u[i] == 13 { i += 1 }
            if i < n && u[i] == 10 { i += 1 }
        }
        return out
    }

    private static func trim(_ s: String) -> String { s.trimmingCharacters(in: .whitespaces) }

    /// Group-code / value pairs. Blank lines in the code position are skipped (values may be blank).
    static func pairs(_ text: String) -> [(Int, String)] {
        let lines = splitLines(text)
        var out: [(Int, String)] = []
        out.reserveCapacity(lines.count / 2)
        var i = 0
        while i < lines.count {
            var c = lines[i]; i += 1
            var blank = trim(c).isEmpty
            while blank {
                if i >= lines.count { return out }
                c = lines[i]; i += 1
                blank = trim(c).isEmpty
            }
            guard let code = Int(trim(c)) else { continue } // desynced (comment / junk): look for the next code
            if i >= lines.count { break }
            out.append((code, lines[i])); i += 1
        }
        return out
    }

    private static func readText(name: String, text: String) -> RawDxf {
        var polys: [RawPoly] = []
        var texts: [RawText] = []
        var blocks: [String: BlockDef] = [:]
        var insUnits = 0
        var section = ""
        var headerVar = ""
        let e = Ent()
        var polyLayer: String? = nil
        var polyClosed = false
        var polyPts: [Double] = []
        var currentBlock: BlockDef? = nil

        func flush() {
            if e.type == "BLOCK" {
                let n = e.str(2)
                let b = BlockDef(e.num(10), e.num(20))
                currentBlock = b
                if !n.isEmpty { blocks[n] = b }
                return
            }
            if e.type == "ENDBLK" { currentBlock = nil; return }
            var p: [RawPoly] = []
            var t: [RawText] = []
            emit(e, &p, &t, blocks, &polyLayer, &polyClosed, &polyPts)
            if let b = currentBlock {
                b.polys.append(contentsOf: p); b.texts.append(contentsOf: t)
            } else {
                polys.append(contentsOf: p); texts.append(contentsOf: t)
            }
        }

        for (code, rawVal) in pairs(text) {
            let value = trim(rawVal)
            if code == 0 {
                if section == "ENTITIES" || section == "BLOCKS" { flush() }
                e.clear()
                e.type = value
                switch value {
                case "ENDSEC": section = ""; currentBlock = nil
                case "ENDBLK": currentBlock = nil
                default: break
                }
                continue
            }
            if e.type == "SECTION" && code == 2 && section.isEmpty {
                section = value
                continue
            }
            if section == "HEADER" {
                if code == 9 { headerVar = value }
                else if headerVar == "$INSUNITS" && code == 70 { insUnits = Int(value) ?? 0 }
                continue
            }
            if section == "BLOCKS" || section == "ENTITIES" {
                e.codes.append(code)
                e.vals.append(value)
            }
        }
        if !e.type.isEmpty && !["ENDSEC", "EOF", "SECTION", "ENDBLK"].contains(e.type) {
            if section == "ENTITIES" || section == "BLOCKS" || section == "" { flush() }
        }
        return RawDxf(name: name, polys: polys, texts: texts, insUnits: insUnits)
    }

    private static let mtextCodes = try! NSRegularExpression(pattern: "\\\\[A-Za-z][^;\\\\]*;")

    private static func emit(
        _ e: Ent,
        _ polys: inout [RawPoly],
        _ texts: inout [RawText],
        _ blocks: [String: BlockDef],
        _ polyLayer: inout String?,
        _ polyClosed: inout Bool,
        _ polyPts: inout [Double]
    ) {
        switch e.type {
        case "LINE":
            polys.append(RawPoly(layer: e.str(8, "0"), pts: [e.num(10), e.num(20), e.num(11), e.num(21)], closed: false))
        case "LWPOLYLINE":
            var pts: [Double] = []
            var px = 0.0
            var hasX = false
            for k in 0..<e.codes.count {
                switch e.codes[k] {
                case 10: px = Double(e.vals[k]) ?? 0.0; hasX = true
                case 20:
                    if hasX { pts.append(px); pts.append(Double(e.vals[k]) ?? 0.0); hasX = false }
                default: break
                }
            }
            if pts.count >= 4 {
                polys.append(RawPoly(layer: e.str(8, "0"), pts: pts, closed: (e.int(70) & 1) == 1))
            }
        case "POLYLINE":
            polyLayer = e.str(8, "0")
            polyClosed = (e.int(70) & 1) == 1
            polyPts.removeAll()
        case "VERTEX":
            if polyLayer != nil && (e.int(70) & 16) == 0 {
                polyPts.append(e.num(10)); polyPts.append(e.num(20))
            }
        case "SEQEND":
            if let l = polyLayer, polyPts.count >= 4 { polys.append(RawPoly(layer: l, pts: polyPts, closed: polyClosed)) }
            polyLayer = nil
            polyPts.removeAll()
        case "CIRCLE":
            let r = e.num(40)
            if r > 0 { polys.append(RawPoly(layer: e.str(8, "0"), pts: arcPts(e.num(10), e.num(20), r, 0.0, 360.0), closed: true)) }
        case "ARC":
            let r = e.num(40)
            if r > 0 {
                polys.append(RawPoly(layer: e.str(8, "0"), pts: arcPts(e.num(10), e.num(20), r, e.num(50), e.num(51)), closed: false))
            }
        case "SPLINE":
            let pts = splinePts(e)
            if pts.count >= 4 { polys.append(RawPoly(layer: e.str(8, "0"), pts: pts, closed: (e.int(70) & 1) == 1)) }
        case "INSERT":
            expandInsert(e, &polys, &texts, blocks, 0)
        case "TEXT":
            texts.append(RawText(layer: e.str(8, "0"), x: e.num(10), y: e.num(20), text: e.str(1)))
        case "MTEXT":
            var sb = ""
            for k in 0..<e.codes.count where e.codes[k] == 3 { sb += e.vals[k] }
            sb += e.str(1)
            var clean = sb.replacingOccurrences(of: "\\P", with: " ")
            clean = mtextCodes.stringByReplacingMatches(in: clean, range: NSRange(clean.startIndex..., in: clean), withTemplate: "")
            clean = clean.replacingOccurrences(of: "{", with: "").replacingOccurrences(of: "}", with: "")
            texts.append(RawText(layer: e.str(8, "0"), x: e.num(10), y: e.num(20), text: clean))
        default:
            break
        }
    }

    private static func expandInsert(_ e: Ent, _ polys: inout [RawPoly], _ texts: inout [RawText],
                                     _ blocks: [String: BlockDef], _ depth: Int) {
        if depth > 8 { return }
        guard let def = blocks[e.str(2)] else { return }
        let ix = e.num(10), iy = e.num(20)
        let sx = Double(e.str(41, "1")) ?? 1.0
        let sy = Double(e.str(42, "1")) ?? 1.0
        let rot = e.num(50) * Double.pi / 180.0
        let c = cos(rot), s = sin(rot)
        let cols = max(1, e.int(70) == 0 ? 1 : e.int(70))
        let rows = max(1, e.int(71) == 0 ? 1 : e.int(71))
        let colSp = e.num(44), rowSp = e.num(45)
        let layerOverride = e.str(8, "")

        func xf(_ x: Double, _ y: Double, _ ox: Double, _ oy: Double) -> (Double, Double) {
            let dx = (x - def.baseX) * sx
            let dy = (y - def.baseY) * sy
            return (ox + dx * c - dy * s, oy + dx * s + dy * c)
        }

        for col in 0..<cols {
            for row in 0..<rows {
                let ox = ix + Double(col) * colSp
                let oy = iy + Double(row) * rowSp
                for p in def.polys {
                    var pts = [Double](repeating: 0, count: p.pts.count)
                    var i = 0
                    while i + 1 < p.pts.count {
                        let t = xf(p.pts[i], p.pts[i + 1], ox, oy)
                        pts[i] = t.0; pts[i + 1] = t.1
                        i += 2
                    }
                    let layer = (p.layer == "0" && !layerOverride.isEmpty) ? layerOverride : p.layer
                    polys.append(RawPoly(layer: layer, pts: pts, closed: p.closed))
                }
                for t in def.texts {
                    let p = xf(t.x, t.y, ox, oy)
                    let layer = (t.layer == "0" && !layerOverride.isEmpty) ? layerOverride : t.layer
                    texts.append(RawText(layer: layer, x: p.0, y: p.1, text: t.text))
                }
            }
        }
    }

    static func arcPts(_ cx: Double, _ cy: Double, _ r: Double, _ startDeg: Double, _ endDeg: Double) -> [Double] {
        var sweep = endDeg - startDeg
        if sweep <= 0 { sweep += 360.0 }
        let n = max(8, min(128, Int(sweep / 6.0) + 1))
        var pts = [Double](repeating: 0, count: (n + 1) * 2)
        for i in 0...n {
            let a = (startDeg + sweep * Double(i) / Double(n)) * Double.pi / 180.0
            pts[2 * i] = cx + r * cos(a)
            pts[2 * i + 1] = cy + r * sin(a)
        }
        return pts
    }

    private static func splinePts(_ e: Ent) -> [Double] {
        var fit: [Double] = []
        var fx = 0.0, hasFitX = false
        var ctrl: [Double] = []
        var cx = 0.0, hasCX = false
        var knots: [Double] = []
        var weights: [Double] = []
        for k in 0..<e.codes.count {
            let v = e.vals[k]
            switch e.codes[k] {
            case 11: fx = Double(v) ?? 0.0; hasFitX = true
            case 21: if hasFitX { fit.append(fx); fit.append(Double(v) ?? 0.0); hasFitX = false }
            case 10: cx = Double(v) ?? 0.0; hasCX = true
            case 20: if hasCX { ctrl.append(cx); ctrl.append(Double(v) ?? 0.0); hasCX = false }
            case 40: knots.append(Double(v) ?? 0.0)
            case 41: weights.append(Double(v) ?? 1.0)
            default: break
            }
        }
        if fit.count >= 4 { return fit }
        if ctrl.count < 4 { return [] }
        let degree = e.int(71) <= 0 ? 3 : e.int(71)
        let nCtrl = ctrl.count / 2
        let knotArr: [Double]
        if knots.count >= nCtrl + degree + 1 {
            knotArr = knots
        } else {
            let m = nCtrl + degree + 1
            knotArr = (0..<m).map { i in
                if i <= degree { return 0.0 }
                if i >= nCtrl { return 1.0 }
                return Double(i - degree) / Double(nCtrl - degree)
            }
        }
        let w = (0..<nCtrl).map { $0 < weights.count ? weights[$0] : 1.0 }
        let u0 = knotArr[degree]
        let u1 = knotArr[nCtrl]
        if u1 <= u0 { return ctrl }
        let samples = max(16, nCtrl * 8)
        var out: [Double] = []
        out.reserveCapacity((samples + 1) * 2)
        for i in 0...samples {
            let u = u0 + (u1 - u0) * (Double(i) / Double(samples)) * 0.999999
            let p = deBoor(degree, knotArr, ctrl, w, u)
            out.append(p.0); out.append(p.1)
        }
        return out
    }

    /// Rational de Boor evaluation of a 2D NURBS curve at parameter u.
    private static func deBoor(_ degree: Int, _ knots: [Double], _ ctrl: [Double], _ w: [Double], _ u: Double) -> (Double, Double) {
        let nCtrl = ctrl.count / 2
        var span = degree
        for i in degree..<max(degree, nCtrl) {
            span = i
            if u < knots[i + 1] { break }
        }
        var dx = [Double](repeating: 0, count: degree + 1)
        var dy = dx, dw = dx
        for j in 0...degree {
            let idx = min(max(span - degree + j, 0), nCtrl - 1)
            dx[j] = ctrl[2 * idx] * w[idx]
            dy[j] = ctrl[2 * idx + 1] * w[idx]
            dw[j] = w[idx]
        }
        if degree >= 1 {
            for r in 1...degree {
                var j = degree
                while j >= r {
                    let i = span - degree + j
                    let lo = max(0, min(i, knots.count - 1))
                    let hi = max(0, min(i + degree - r + 1, knots.count - 1))
                    let den = knots[hi] - knots[lo]
                    let a = den != 0.0 ? (u - knots[lo]) / den : 0.0
                    dx[j] = (1 - a) * dx[j - 1] + a * dx[j]
                    dy[j] = (1 - a) * dy[j - 1] + a * dy[j]
                    dw[j] = (1 - a) * dw[j - 1] + a * dw[j]
                    j -= 1
                }
            }
        }
        let ww = dw[degree] == 0.0 ? 1.0 : dw[degree]
        return (dx[degree] / ww, dy[degree] / ww)
    }
}
