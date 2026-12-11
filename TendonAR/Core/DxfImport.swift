import Foundation

/// Which part of the job a drawing plays.
enum DxfRole: String, CaseIterable {
    case x, y, ga
    var label: String {
        switch self {
        case .x: return "X tendons"
        case .y: return "Y tendons"
        case .ga: return "GA"
        }
    }
}

struct DxfAssignment: Equatable {
    let name: String
    let role: DxfRole?
}

/// Pure helpers for deciding whether a shared file is a DXF and which role (X / Y / GA) it should take.
/// Ported 1:1 from the Android DxfImport.kt, so the same rules apply to WhatsApp, Mail and Files shares.
enum DxfImport {

    static let dxfMimes: Set<String> = [
        "application/dxf", "image/vnd.dxf", "image/x-dxf", "application/x-dxf",
        "application/x-autocad", "application/acad", "application/vnd.autodesk.autocad.dxf"
    ]

    /// MIME types WhatsApp, Mail and Files often use for a document they don't recognise.
    static let genericMimes: Set<String> = [
        "application/octet-stream", "application/download", "application/binary",
        "application/force-download", "text/plain", "*/*"
    ]

    static func normalizeMime(_ mime: String?) -> String? {
        guard let m = mime?.trimmingCharacters(in: .whitespaces), !m.isEmpty else { return nil }
        return String(m.lowercased().split(separator: ";", omittingEmptySubsequences: false).first ?? "")
            .trimmingCharacters(in: .whitespaces)
    }

    static func fileNameOf(_ pathOrName: String?) -> String? {
        guard let p = pathOrName, !p.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        var s = Substring(p)
        if let i = s.lastIndex(of: "/") { s = s[s.index(after: i)...] }
        if let i = s.lastIndex(of: "\\") { s = s[s.index(after: i)...] }
        if let i = s.lastIndex(of: ":") { s = s[s.index(after: i)...] }
        let out = String(s)
        return out.trimmingCharacters(in: .whitespaces).isEmpty ? nil : out
    }

    static func hasDxfExtension(_ name: String?) -> Bool {
        guard let n = fileNameOf(name)?.lowercased() else { return false }
        return n.hasSuffix(".dxf")
    }

    static func isDxfMime(_ mime: String?) -> Bool {
        guard let m = normalizeMime(mime) else { return false }
        return dxfMimes.contains(m) || m.hasSuffix("/dxf") || m.hasSuffix("+dxf") || m.contains("dxf")
    }

    static func isGenericShareMime(_ mime: String?) -> Bool {
        guard let m = normalizeMime(mime) else { return true }
        return genericMimes.contains(m)
    }

    /// A ".dxf" name always wins. Otherwise a DXF MIME or a generic share MIME is accepted.
    static func shouldAttemptImport(name: String?, mime: String?) -> Bool {
        if hasDxfExtension(name) || isDxfMime(mime) { return true }
        return isGenericShareMime(mime)
    }

    static func notDxfMessage(_ name: String?, mime: String? = nil, because: String? = nil) -> String {
        let shown = fileNameOf(name) ?? "This file"
        let extra = (because ?? "").trimmingCharacters(in: .whitespaces).isEmpty ? "" : " \(because!)"
        var mimeNote = ""
        if let m = normalizeMime(mime), !m.isEmpty, m != "*/*" { mimeNote = " (type \(m))" }
        return "\(shown)\(mimeNote) is not a DXF drawing.\(extra) " +
            "Tendon AR opens .dxf files from RAM Concept, AutoCAD, BricsCAD, ZWCAD or Revit. " +
            "Share the DXF itself, not a photo, PDF or zip."
    }

    static func looksLikeDxfBytes(_ data: Data) -> Bool {
        if data.isEmpty { return false }
        if DxfReader.isBinaryDxf(data) { return true }
        let head = String(DxfReader.decodeText(data.prefix(64_000)).prefix(16_000)).uppercased()
        return head.contains("SECTION") &&
            (head.contains("ENTITIES") || head.contains("HEADER") || head.contains("BLOCKS") || head.contains("EOF"))
    }

    /// Latitude -> X, Longitude -> Y, Mesh or no tendon layer -> GA. nil = the user must choose.
    static func suggestRole(_ layers: [String]) -> DxfRole? {
        func has(_ s: String) -> Bool { layers.contains { $0.range(of: s, options: .caseInsensitive) != nil } }
        let hasLat = has("latitude"), hasLong = has("longitude"), hasMesh = has("mesh"), hasTendon = has("tendon")
        if hasLat && !hasLong { return .x }
        if hasLong && !hasLat { return .y }
        if hasLat && hasLong { return nil }
        if hasMesh { return .ga }
        if !hasTendon { return .ga }
        return nil
    }

    static func assignAll(_ files: [(String, [String])]) -> [DxfAssignment] {
        files.map { DxfAssignment(name: $0.0, role: suggestRole($0.1)) }
    }

    /// Parse bytes that are believed to be a drawing. Same checks as the Android parseDxf().
    static func parse(name: String, data: Data) throws -> RawDxf {
        if !looksLikeDxfBytes(data) && !hasDxfExtension(name) { throw DxfError(notDxfMessage(name)) }
        let raw = try DxfReader.read(name: name, data: data)
        if raw.polys.isEmpty {
            throw DxfError("no lines or polylines found in \(name). Export an ASCII / text DXF from RAM Concept or AutoCAD.")
        }
        return raw
    }
}
