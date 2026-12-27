import UIKit
import Photos

/// A4 PDF report and AR photo saving (Android Report.kt). Files go to Documents/IronAxisTendonAR, which shows in
/// the Files app under On My iPhone › Tendon AR; PDFs open the share sheet, photos also go to Photos.
enum Report {
    static let folder = "IronAxisTendonAR"
    static let credit = "Iron Axis Tendon AR, app by Iron Axis, Shahid PK"
    static let hold = "Hold point: screening aid only. Confirm tendon position by GPR / cover meter scan before coring or drilling."
    static let pdfSavedMessage = "PDF saved to Files › Tendon AR › \(folder)"

    private static func safe(_ s: String) -> String {
        var out = ""
        var last = false
        for ch in s.unicodeScalars {
            let ok = (ch >= "A" && ch <= "Z") || (ch >= "a" && ch <= "z") || (ch >= "0" && ch <= "9") || ch == "_" || ch == "-"
            if ok { out.unicodeScalars.append(ch); last = false } else if !last { out += "_"; last = true }
        }
        return String(out.prefix(40))
    }

    static func exportDir() throws -> URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let d = docs.appendingPathComponent(folder, isDirectory: true)
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    /// A4 PDF: inputs, plan with checked points, point schedule.
    static func buildPdf(project p: Project = .shared) throws -> URL {
        let pw: CGFloat = 595, ph: CGFloat = 842, m: CGFloat = 36
        let right = pw - m
        let fTitle = Theme.bold(15), fB = Theme.bold(8.5), fT = Theme.regular(8.5), fS = Theme.regular(7)
        let marks = p.marksCopy()
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: pw, height: ph))
        let data = renderer.pdfData { ctx in
            let c = ctx.cgContext
            var pageNo = 0
            var y: CGFloat = 0
            var open = false
            func text(_ s: String, _ x: CGFloat, _ yy: CGFloat, _ f: UIFont, _ col: UIColor = .black) { PlanPainter.text(s, x, yy, f, col) }
            func line(_ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat, _ w: CGFloat, _ col: UIColor) {
                c.setStrokeColor(col.cgColor); c.setLineWidth(w)
                c.move(to: CGPoint(x: x1, y: y1)); c.addLine(to: CGPoint(x: x2, y: y2)); c.strokePath()
            }
            func finishPage() {
                guard open else { return }
                line(m, ph - 40, right, ph - 40, 0.3, .gray)
                text(hold, m, ph - 30, fS, .darkGray)
                text(credit, m, ph - 20, fS, .darkGray)
                let pn = "Page \(pageNo)" as NSString
                let w = pn.size(withAttributes: [.font: fS]).width
                text(pn as String, right - w, ph - 20, fS, .darkGray)
                open = false
            }
            func newPage() {
                finishPage()
                pageNo += 1
                ctx.beginPage()
                open = true
                c.setFillColor(UIColor.white.cgColor); c.fill(CGRect(x: 0, y: 0, width: pw, height: ph))
                text("Tendon clearance check for drill and core points", m, m + 12, fTitle)
                text([p.projectName, p.level].filter { !$0.isEmpty }.joined(separator: ", "), m, m + 26, fT)
                line(m, m + 32, right, m + 32, 0.6, .black)
                y = m + 46
            }
            func kv(_ k: String, _ v: String) { text(k, m, y, fB); text(v, m + 110, y, fT); y += 12 }

            newPage()
            kv("Date", Stamp.dateTime(Date()))
            kv("X tendon file", p.rawX.map { "\($0.name)  (\(p.count("X")) tendons)" } ?? "-")
            kv("Y tendon file", p.rawY.map { "\($0.name)  (\(p.count("Y")) tendons)" } ?? "-")
            kv("GA reference file", p.rawGa?.name ?? "-")
            kv("Duct width / keep-out", "\(p.ductW.f0) mm / \(p.clearance.f0) mm each side of duct")
            kv("Slab thickness", p.slabT > 0 ? "\(p.slabT.f0) mm" : "-")
            kv("Reference A", p.refA.map { "X \($0.0.f0)  Y \($0.1.f0)" } ?? "-")
            kv("Reference B", p.refB.map { "X \($0.0.f0)  Y \($0.1.f0)   (A-B \(p.abDistance().f0) mm)" } ?? "-")
            kv("Alignment check", p.alignNote.isEmpty ? "-" : p.alignNote)
            let nClear = marks.filter { $0.status == Project.stClear }.count
            kv("Points", "\(marks.count) checked, \(nClear) clear, \(marks.count - nClear) keep-out or on duct")

            y += 4
            let planTop = y, planH: CGFloat = 330
            c.setStrokeColor(UIColor.black.cgColor); c.setLineWidth(0.6)
            c.stroke(CGRect(x: m, y: planTop, width: right - m, height: planH))
            if let bb = p.bounds() {
                c.saveGState()
                c.clip(to: CGRect(x: m, y: planTop, width: right - m, height: planH))
                PlanPainter.draw(c, Xf.fit(bb, m, planTop, right - m, planH, 12), 0.55, project: p)
                c.restoreGState()
            }
            y = planTop + planH + 10
            text("Red = X tendons   Blue = Y tendons   Grey = GA reference   A / B = alignment points   " +
                 "Dots = checked points (green clear, orange keep-out, red on duct)", m, y, fS, .darkGray)
            y += 16

            let cols: [CGFloat] = [m, m + 26, m + 86, m + 146, m + 196, m + 250, m + 296, m + 446]
            let heads = ["No", "Drawing X", "Drawing Y", "Clear mm", "Status", "Nearest", "Profile CGS (mm)", "Time"]
            func tableHead() {
                for i in heads.indices { text(heads[i], cols[i], y, fB) }
                y += 4; line(m, y, right, y, 0.6, .black); y += 11
            }
            tableHead()
            if marks.isEmpty { text("No points marked yet", m, y, fT) }
            for mk in marks {
                if y > ph - 56 { newPage(); tableHead() }
                let row = ["\(mk.no)", mk.x.f0, mk.y.f0, mk.clear.isNaN ? "-" : mk.clear.f0, statusWord(mk.status), mk.nearest, mk.profile, Stamp.dateTime(mk.time)]
                for i in row.indices { text(row[i], cols[i], y, fT, i == 4 ? PlanPainter.color(for: mk.status) : .black) }
                y += 3; line(m, y, right, y, 0.3, .gray); y += 10
            }
            finishPage()
        }
        let url = try exportDir().appendingPathComponent("TendonAR_\(safe(p.projectName))_\(Stamp.file()).pdf")
        try data.write(to: url, options: .atomic)
        return url
    }

    /// Saves the AR photo to Documents/IronAxisTendonAR and, when allowed, to Photos.
    static func savePhoto(_ img: UIImage, done: @escaping (String) -> Void) {
        let name = "TendonAR_\(safe(Project.shared.projectName))_\(Stamp.file()).jpg"
        var savedFile = false
        if let jpg = img.jpegData(compressionQuality: 0.92), let dir = try? exportDir() {
            savedFile = (try? jpg.write(to: dir.appendingPathComponent(name), options: .atomic)) != nil
        }
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else {
                DispatchQueue.main.async { done(savedFile ? "Photo saved to Files › Tendon AR › \(folder)" : "Photo could not be saved") }
                return
            }
            PHPhotoLibrary.shared().performChanges({
                PHAssetChangeRequest.creationRequestForAsset(from: img)
            }) { ok, _ in
                DispatchQueue.main.async {
                    done(ok ? "Photo saved to Photos" : (savedFile ? "Photo saved to Files › Tendon AR › \(folder)" : "Photo could not be saved"))
                }
            }
        }
    }
}
