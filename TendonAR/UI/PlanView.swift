import SwiftUI
import UIKit

/// Drawing (mm, y up) <-> screen (pt, y down).
struct Xf {
    let s: Double, ox: Double, oy: Double
    func sx(_ x: Double) -> CGFloat { CGFloat(x * s + ox) }
    func sy(_ y: Double) -> CGFloat { CGFloat(-y * s + oy) }
    func wx(_ px: CGFloat) -> Double { (Double(px) - ox) / s }
    func wy(_ py: CGFloat) -> Double { -(Double(py) - oy) / s }

    static func fit(_ b: [Double], _ l: CGFloat, _ t: CGFloat, _ w: CGFloat, _ h: CGFloat, _ pad: CGFloat) -> Xf {
        let bw = max(b[2] - b[0], 1.0), bh = max(b[3] - b[1], 1.0)
        let s = min((Double(w) - 2 * Double(pad)) / bw, (Double(h) - 2 * Double(pad)) / bh)
        let cx = (b[0] + b[2]) / 2.0, cy = (b[1] + b[3]) / 2.0
        return Xf(s: s, ox: Double(l) + Double(w) / 2.0 - cx * s, oy: Double(t) + Double(h) / 2.0 + cy * s)
    }
}

/// Shared plan drawing for the screen and the PDF (Android PlanPainter). Needs a current UIKit graphics context.
enum PlanPainter {
    static let red = UIColor(red: 198 / 255, green: 40 / 255, blue: 40 / 255, alpha: 1)
    static let blue = UIColor(red: 21 / 255, green: 101 / 255, blue: 192 / 255, alpha: 1)
    static let green = UIColor(red: 46 / 255, green: 125 / 255, blue: 50 / 255, alpha: 1)
    static let orange = UIColor(red: 239 / 255, green: 108 / 255, blue: 0, alpha: 1)
    static let grey = UIColor(white: 150 / 255, alpha: 1)

    static func color(for status: String) -> UIColor {
        switch status {
        case Project.stClear: return green
        case Project.stKeep: return orange
        default: return red
        }
    }

    private static func path(_ p: [Double], _ xf: Xf) -> CGPath {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: xf.sx(p[0]), y: xf.sy(p[1])))
        var i = 2
        while i + 1 < p.count { path.addLine(to: CGPoint(x: xf.sx(p[i]), y: xf.sy(p[i + 1]))); i += 2 }
        return path
    }

    /// Text drawn with its baseline at y, like Canvas.drawText.
    static func text(_ s: String, _ x: CGFloat, _ y: CGFloat, _ font: UIFont, _ color: UIColor) {
        (s as NSString).draw(at: CGPoint(x: x, y: y - font.ascender), withAttributes: [.font: font, .foregroundColor: color])
    }

    /// dp = stroke / text scale (1 on screen, ~0.55 in the PDF).
    static func draw(_ c: CGContext, _ xf: Xf, _ dp: CGFloat, project p: Project = .shared) {
        c.saveGState()
        c.setLineJoin(.round); c.setLineCap(.round)
        c.setStrokeColor(grey.cgColor); c.setLineWidth(0.8 * dp)
        for r in p.refPolys where r.count >= 4 { c.addPath(path(r, xf)); c.strokePath() }
        c.setLineWidth(1.6 * dp)
        for t in p.tendons {
            c.setStrokeColor((t.dir == "X" ? red : blue).cgColor)
            c.addPath(path(t.pts, xf)); c.strokePath()
        }
        func dot(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ col: UIColor) {
            c.setFillColor(col.cgColor); c.fillEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
        }
        func refMark(_ pt: (Double, Double)?, _ label: String) {
            guard let pt = pt else { return }
            let x = xf.sx(pt.0), y = xf.sy(pt.1)
            dot(x, y, 5 * dp, green); dot(x, y, 2 * dp, .white)
            text(label, x + 7 * dp, y - 7 * dp, Theme.bold(12 * dp), green)
        }
        refMark(p.refA, "A")
        refMark(p.refB, "B")
        let f = Theme.bold(10 * dp)
        for m in p.marksCopy() {
            let x = xf.sx(m.x), y = xf.sy(m.y)
            dot(x, y, 3.5 * dp, color(for: m.status))
            text("\(m.no)", x + 5 * dp, y + 4 * dp, f, .black)
        }
        c.restoreGState()
    }
}

final class PlanUIView: UIView, UIGestureRecognizerDelegate {
    var pickMode = 0 { didSet { setNeedsDisplay() } }
    var onPick: ((Int, Double, Double) -> Void)?
    private var xf: Xf?
    private var lastSize: CGSize = .zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .white
        contentMode = .redraw
        isMultipleTouchEnabled = true
        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(onPinch(_:)))
        let pan = UIPanGestureRecognizer(target: self, action: #selector(onPan(_:)))
        let dbl = UITapGestureRecognizer(target: self, action: #selector(onDouble))
        dbl.numberOfTapsRequired = 2
        let tap = UITapGestureRecognizer(target: self, action: #selector(onTap(_:)))
        tap.require(toFail: dbl)
        for g in [pinch, pan, dbl, tap] as [UIGestureRecognizer] { g.delegate = self; addGestureRecognizer(g) }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith o: UIGestureRecognizer) -> Bool { true }

    override func layoutSubviews() {
        super.layoutSubviews()
        if bounds.size != lastSize { lastSize = bounds.size; fit() }
    }

    func fit() {
        if let b = Project.shared.bounds(), bounds.width > 0, bounds.height > 0 {
            xf = Xf.fit(b, 0, 0, bounds.width, bounds.height, 18)
        } else { xf = nil }
        setNeedsDisplay()
    }

    @objc private func onPinch(_ g: UIPinchGestureRecognizer) {
        guard let f = xf, g.state == .changed || g.state == .ended else { return }
        let p = g.location(in: self)
        let wx = f.wx(p.x), wy = f.wy(p.y)
        let s = f.s * Double(g.scale)
        xf = Xf(s: s, ox: Double(p.x) - wx * s, oy: Double(p.y) + wy * s)
        g.scale = 1
        setNeedsDisplay()
    }

    @objc private func onPan(_ g: UIPanGestureRecognizer) {
        guard let f = xf else { return }
        let t = g.translation(in: self)
        xf = Xf(s: f.s, ox: f.ox + Double(t.x), oy: f.oy + Double(t.y))
        g.setTranslation(.zero, in: self)
        setNeedsDisplay()
    }

    @objc private func onDouble() { fit() }

    @objc private func onTap(_ g: UITapGestureRecognizer) {
        guard pickMode != 0, let f = xf else { return }
        let pt = g.location(in: self)
        var bx = f.wx(pt.x), by = f.wy(pt.y)
        var bd: CGFloat = 40
        func test(_ p: [Double]) {
            var i = 0
            while i + 1 < p.count {
                let d = hypot(f.sx(p[i]) - pt.x, f.sy(p[i + 1]) - pt.y)
                if d < bd { bd = d; bx = p[i]; by = p[i + 1] }
                i += 2
            }
        }
        for t in Project.shared.tendons { test(t.pts) }
        for r in Project.shared.refPolys { test(r) }
        let which = pickMode
        pickMode = 0
        onPick?(which, bx, by)
    }

    override func draw(_ rect: CGRect) {
        guard let c = UIGraphicsGetCurrentContext() else { return }
        c.setFillColor(UIColor.white.cgColor); c.fill(bounds)
        c.setStrokeColor(UIColor.lightGray.cgColor); c.setLineWidth(1)
        c.stroke(bounds.insetBy(dx: 0.5, dy: 0.5))
        guard let f = xf else {
            PlanPainter.text("Load the RAM Concept X / Y tendon DXF exports", 12, 28, Theme.regular(14), .gray)
            return
        }
        c.saveGState(); c.clip(to: bounds)
        PlanPainter.draw(c, f, 1)
        c.restoreGState()
        if pickMode != 0 {
            PlanPainter.text("TAP POINT \(pickMode == 1 ? "A" : "B")  (snaps to nearest vertex)", 12, 24, Theme.bold(14), PlanPainter.green)
        }
    }
}

struct PlanView: UIViewRepresentable {
    @ObservedObject var model: AppModel

    func makeUIView(context: Context) -> PlanUIView {
        let v = PlanUIView(frame: .zero)
        v.onPick = { which, x, y in model.picked(which, x, y) }
        context.coordinator.fitToken = model.fitToken
        return v
    }

    func updateUIView(_ v: PlanUIView, context: Context) {
        if v.pickMode != model.pickMode { v.pickMode = model.pickMode }
        if context.coordinator.fitToken != model.fitToken {
            context.coordinator.fitToken = model.fitToken
            v.fit()
        }
        v.setNeedsDisplay()
    }

    func makeCoordinator() -> Coord { Coord() }
    final class Coord { var fitToken = 0 }
}
