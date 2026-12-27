import Foundation

/// Drawing -> AR world solve from the two reference points (rotation about vertical + translation, no scale).
/// Same maths as the Android ArRenderer.align(). World is metres, Y up; drawing is mm, y up.
/// Local plan frame: origin = reference A, X = drawing x (m), Z = -drawing y (m).
struct Alignment {
    let refA: (Double, Double)
    let refB: (Double, Double)
    let worldA: (Double, Double)   // (x, z)
    let worldB: (Double, Double)
    let cosA: Double
    let sinA: Double
    let yPlane: Double
    let measuredMm: Double
    let drawingMm: Double
    let levelDiffMm: Double

    init(refA: (Double, Double), refB: (Double, Double), worldA: (Double, Double), worldB: (Double, Double), yA: Double, yB: Double) {
        self.refA = refA; self.refB = refB; self.worldA = worldA; self.worldB = worldB
        let ux = (refB.0 - refA.0) / 1000.0
        let uz = -(refB.1 - refA.1) / 1000.0
        let wx = worldB.0 - worldA.0
        let wz = worldB.1 - worldA.1
        let ang = atan2(wz, wx) - atan2(uz, ux)
        cosA = cos(ang); sinA = sin(ang)
        yPlane = (yA + yB) / 2.0 + 0.002
        measuredMm = hypot(wx, wz) * 1000.0
        drawingMm = hypot(ux, uz) * 1000.0
        levelDiffMm = abs(yA - yB) * 1000.0
    }

    var diffMm: Double { measuredMm - drawingMm }
    var pct: Double { drawingMm > 0 ? diffMm / drawingMm * 100.0 : 0.0 }
    /// Same thresholds as Android: more than 75 mm or 1.5 % off.
    var warn: Bool { abs(diffMm) > 75.0 || abs(pct) > 1.5 }

    var note: String {
        "A to B measured \(measuredMm.f0) mm, drawing \(drawingMm.f0) mm " +
            "(\(diffMm >= 0 ? "+" : "")\(diffMm.f0) mm, \(pct.f2) %), level difference \(levelDiffMm.f0) mm"
    }

    /// Local plan-frame coordinates (metres) of a drawing point.
    func local(_ x: Double, _ y: Double) -> (Double, Double) {
        ((x - refA.0) / 1000.0, -(y - refA.1) / 1000.0)
    }

    /// World (x, z) of a drawing point.
    func toWorld(_ x: Double, _ y: Double) -> (Double, Double) {
        let l = local(x, y)
        return (worldA.0 + cosA * l.0 - sinA * l.1, worldA.1 + sinA * l.0 + cosA * l.1)
    }

    /// Drawing (x, y) mm of a world point on the slab.
    func toDrawing(_ px: Double, _ pz: Double) -> (Double, Double) {
        let dx = px - worldA.0
        let dz = pz - worldA.1
        let lx = cosA * dx + sinA * dz
        let lz = -sinA * dx + cosA * dz
        return (refA.0 + lx * 1000.0, refA.1 - lz * 1000.0)
    }
}
