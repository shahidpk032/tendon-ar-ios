import ARKit
import AVFoundation
import SceneKit
import UIKit

/// ARKit port of the Android ArRenderer + ArActivity logic: centre-cross hit on the slab, anchors A and B,
/// drawing -> world alignment, overlay (ducts, keep-out bands, GA lines, A/B and marked points), live readings.
final class ARController: NSObject, ObservableObject, ARSessionDelegate {
    let sceneView = ARSCNView(frame: .zero)
    private let p = Project.shared

    @Published var hasA = false
    @Published var aligned = false
    @Published var stepWarn = false
    @Published var readText = "TRACKING…"
    @Published var readColor = Theme.darkGray
    @Published var subText = ""
    @Published var reticleColor = UIColor.gray
    @Published var toast: String?
    @Published var failure: String?
    @Published var alignWarning: String?

    private var anchorA: UUID?
    private var anchorB: UUID?
    private var alignment: Alignment?
    private var lastHit: simd_float4x4?
    private var lastReading: Reading?
    private var lastStatus: TimeInterval = 0
    private var lastState = ""
    private(set) var lastReadText = ""
    private var toastWork: DispatchWorkItem?

    private let overlay = SCNNode()
    private var marksNode: SCNNode?
    private var built = false
    private var builtMarks = -1
    private let haptic = UINotificationFeedbackGenerator()

    var stepText: String {
        if aligned { return p.alignNote }
        if !hasA { return "STEP 1 — Stand over reference point A (green on the plan). Put the cross exactly on A on the slab and press SET A." }
        return "STEP 2 — Walk to reference point B. Put the cross exactly on B and press SET B."
    }

    override init() {
        super.init()
        sceneView.scene = SCNScene()
        sceneView.automaticallyUpdatesLighting = false
        sceneView.rendersCameraGrain = false
        sceneView.scene.rootNode.addChildNode(overlay)
        overlay.isHidden = true
    }

    // MARK: lifecycle

    func prepare() {
        guard ARWorldTrackingConfiguration.isSupported else {
            failure = "This device does not support ARKit world tracking."; return
        }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: run()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { ok in
                DispatchQueue.main.async {
                    if ok { self.run() } else { self.failure = "Camera permission is needed for AR." }
                }
            }
        default:
            failure = "Camera permission is needed for AR. Allow it in Settings › Tendon AR › Camera."
        }
    }

    private func run() {
        let cfg = ARWorldTrackingConfiguration()
        cfg.planeDetection = [.horizontal]
        cfg.isAutoFocusEnabled = true
        cfg.isLightEstimationEnabled = false
        sceneView.session.delegate = self
        sceneView.session.run(cfg, options: [.resetTracking, .removeExistingAnchors])
        UIApplication.shared.isIdleTimerDisabled = true
    }

    func pause() {
        sceneView.session.pause()
        UIApplication.shared.isIdleTimerDisabled = false
    }

    func showToast(_ t: String) {
        toastWork?.cancel()
        toast = t
        let w = DispatchWorkItem { [weak self] in self?.toast = nil }
        toastWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: w)
    }

    // MARK: buttons

    func setA() {
        guard let hit = lastHit else { showToast("Aim the cross at the detected slab first"); return }
        clearAnchors()
        let a = ARAnchor(name: "A", transform: hit)
        sceneView.session.add(anchor: a)
        anchorA = a.identifier
        hasA = true
        showToast("A set — now go to B")
    }

    func setB() {
        if anchorA == nil { showToast("Set A first"); return }
        guard let hit = lastHit else { showToast("Aim the cross at the detected slab first"); return }
        if let b = anchorB, let old = sceneView.session.currentFrame?.anchors.first(where: { $0.identifier == b }) {
            sceneView.session.remove(anchor: old)
        }
        let b = ARAnchor(name: "B", transform: hit)
        sceneView.session.add(anchor: b)
        anchorB = b.identifier
        align(first: true, anchors: (sceneView.session.currentFrame?.anchors ?? []) + [b])
    }

    func mark() {
        guard aligned, let r = lastReading else { showToast("Aim the cross at the slab after alignment"); return }
        let m = p.addMark(r)
        showToast("Point \(m.no) saved — \(m.status)")
    }

    func realign() {
        clearAnchors()
        hasA = false
    }

    func photo() {
        let shot = sceneView.snapshot()
        let text = lastReadText
        DispatchQueue.global(qos: .userInitiated).async {
            let img = ARController.annotate(shot, text)
            Report.savePhoto(img) { [weak self] msg in self?.showToast(msg) }
        }
    }

    private func clearAnchors() {
        for id in [anchorA, anchorB].compactMap({ $0 }) {
            if let a = sceneView.session.currentFrame?.anchors.first(where: { $0.identifier == id }) { sceneView.session.remove(anchor: a) }
        }
        anchorA = nil; anchorB = nil
        alignment = nil
        aligned = false
        overlay.isHidden = true
        lastState = ""
    }

    // MARK: alignment

    private func align(first: Bool, anchors: [ARAnchor]) {
        guard let ida = anchorA, let idb = anchorB,
              let a = anchors.first(where: { $0.identifier == ida }), let b = anchors.first(where: { $0.identifier == idb }),
              let ra = p.refA, let rb = p.refB else { return }
        let pa = a.transform.columns.3, pb = b.transform.columns.3
        let al = Alignment(refA: ra, refB: rb, worldA: (Double(pa.x), Double(pa.z)), worldB: (Double(pb.x), Double(pb.z)),
                           yA: Double(pa.y), yB: Double(pb.y))
        alignment = al
        let c = Float(al.cosA), s = Float(al.sinA)
        overlay.simdTransform = simd_float4x4(columns: (
            SIMD4<Float>(c, 0, s, 0),
            SIMD4<Float>(0, 1, 0, 0),
            SIMD4<Float>(-s, 0, c, 0),
            SIMD4<Float>(pa.x, Float(al.yPlane), pa.z, 1)))
        if !built { buildOverlay() }
        overlay.isHidden = false
        if first {
            aligned = true
            p.alignNote = al.note
            stepWarn = al.warn
            if al.warn {
                alignWarning = "\(al.note)\n\nThe distance A-B on site does not match the drawing. Check that A and B were placed on the right points, then RE-ALIGN."
            }
        }
    }

    // MARK: frame loop (main thread)

    func session(_ session: ARSession, didUpdate frame: ARFrame) {
        var tracking = false
        var trackMsg = ""
        switch frame.camera.trackingState {
        case .normal: tracking = true
        case .notAvailable: trackMsg = "AR session problem — go back and start again"
        case .limited(let r):
            switch r {
            case .excessiveMotion: trackMsg = "Moving too fast — move slowly"
            case .insufficientFeatures: trackMsg = "Plain surface — aim where there are joints, marks or objects"
            default: trackMsg = "Hold steady and move the phone slowly"
            }
        }
        lastHit = tracking ? centerHit() : nil
        if aligned {
            align(first: false, anchors: frame.anchors)
            if p.markCount != builtMarks { buildMarks() }
        }
        var reading: Reading?
        if tracking, aligned, let al = alignment, let h = lastHit {
            let d = al.toDrawing(Double(h.columns.3.x), Double(h.columns.3.z))
            reading = p.read(d.0, d.1)
        }
        lastReading = reading
        let now = frame.timestamp
        if now - lastStatus > 0.1 {
            lastStatus = now
            render(tracking: tracking, trackMsg: trackMsg, hit: lastHit != nil, reading: reading)
        }
    }

    func session(_ session: ARSession, didFailWithError error: Error) {
        failure = "Could not start AR: \(error.localizedDescription)"
    }

    func sessionWasInterrupted(_ session: ARSession) { showToast("Camera paused") }

    private func centerHit() -> simd_float4x4? {
        let pt = CGPoint(x: sceneView.bounds.midX, y: sceneView.bounds.midY)
        for target in [ARRaycastQuery.Target.existingPlaneGeometry, .existingPlaneInfinite] {
            if let q = sceneView.raycastQuery(from: pt, allowing: target, alignment: .horizontal),
               let r = sceneView.session.raycast(q).first {
                return r.worldTransform
            }
        }
        return nil
    }

    private func render(tracking: Bool, trackMsg: String, hit: Bool, reading: Reading?) {
        if !tracking {
            readText = "TRACKING…"; readColor = Theme.darkGray; subText = trackMsg; reticleColor = .gray
            return
        }
        if !aligned {
            readText = hit ? "SLAB FOUND — AIM AT \(hasA ? "B" : "A")" : "SCAN THE SLAB"
            readColor = .black
            subText = hit ? "The cross is on the detected slab surface" : "Move the phone slowly over the slab until the cross turns white"
            reticleColor = hit ? .white : .gray
            return
        }
        guard let r = reading, let n = r.near else {
            readText = "AIM AT THE SLAB"; readColor = Theme.darkGray; subText = ""; reticleColor = .gray
            return
        }
        let col = PlanPainter.color(for: r.status)
        readText = r.status == Project.stOn ? "ON DUCT — DO NOT DRILL" : "\(r.status)   \(r.clear.f0) mm"
        readColor = col
        reticleColor = col
        var sb = "Nearest \(n.tendon.label)  ·  centreline \(n.centreDist.f0) mm  ·  duct \(p.ductW.f0)  ·  keep-out \(p.clearance.f0)\n"
        if let pr = r.prof {
            sb += "Profile CGS ≈ \(pr.value.f0) mm above soffit"
            if p.slabT > 0 { sb += " (≈ \((p.slabT - pr.value).f0) mm below top)" }
            sb += "  ·  control point \((r.profDist / 1000.0).f2) m away\n"
        }
        sb += "Drawing  X \(r.x.f0)   Y \(r.y.f0)"
        subText = sb
        lastReadText = readText + "\n" + sb
        if r.status != lastState {
            if r.status != Project.stClear { haptic.notificationOccurred(.warning) }
            lastState = r.status
        }
    }

    // MARK: overlay geometry (local plan frame: X = drawing x m, Z = -drawing y m, origin = A)

    private func buildOverlay() {
        guard let al = alignment else { return }
        overlay.childNodes.forEach { $0.removeFromParentNode() }
        let half = p.ductW / 2.0
        var refs: [SCNVector3] = []
        for poly in p.refPolys {
            var i = 0
            while i + 3 < poly.count {
                let a = al.local(poly[i], poly[i + 1]), b = al.local(poly[i + 2], poly[i + 3])
                refs.append(SCNVector3(Float(a.0), 0, Float(a.1))); refs.append(SCNVector3(Float(b.0), 0, Float(b.1)))
                i += 2
            }
        }
        add(Overlay.lines(refs, .white, alpha: 0.75), order: 1)
        add(Overlay.triangles(ribbons("X", half + p.clearance, al), UIColor(red: 1, green: 0.84, blue: 0, alpha: 1), alpha: 0.22), order: 2)
        add(Overlay.triangles(ribbons("Y", half + p.clearance, al), UIColor(red: 1, green: 0.84, blue: 0, alpha: 1), alpha: 0.22), order: 2)
        add(Overlay.triangles(ribbons("X", half, al), UIColor(red: 0.86, green: 0.12, blue: 0.12, alpha: 1), alpha: 0.85), order: 3)
        add(Overlay.triangles(ribbons("Y", half, al), UIColor(red: 0.10, green: 0.40, blue: 0.85, alpha: 1), alpha: 0.85), order: 3)
        var ab: [SCNVector3] = []
        Overlay.cross(&ab, 0, 0, 0.25)
        if let rb = p.refB { let l = al.local(rb.0, rb.1); Overlay.cross(&ab, Float(l.0), Float(l.1), 0.25) }
        add(Overlay.triangles(ab, UIColor(red: 0.18, green: 0.80, blue: 0.25, alpha: 1), alpha: 1), order: 4)
        built = true
        buildMarks()
    }

    private func buildMarks() {
        marksNode?.removeFromParentNode()
        marksNode = nil
        guard let al = alignment else { return }
        let list = p.marksCopy()
        var v: [SCNVector3] = []
        for m in list { let l = al.local(m.x, m.y); Overlay.cross(&v, Float(l.0), Float(l.1), 0.08) }
        if let n = Overlay.triangles(v, UIColor(red: 1, green: 0.45, blue: 0, alpha: 1), alpha: 1) {
            n.renderingOrder = 5
            overlay.addChildNode(n)
            marksNode = n
        }
        builtMarks = list.count
    }

    private func add(_ n: SCNNode?, order: Int) {
        guard let n = n else { return }
        n.renderingOrder = order
        overlay.addChildNode(n)
    }

    private func ribbons(_ dir: Character, _ halfMm: Double, _ al: Alignment) -> [SCNVector3] {
        var out: [SCNVector3] = []
        let h = Float(halfMm / 1000.0)
        for t in p.tendons where t.dir == dir {
            let pts = t.pts
            var i = 0
            while i + 3 < pts.count {
                let a = al.local(pts[i], pts[i + 1]), b = al.local(pts[i + 2], pts[i + 3])
                Overlay.segment(&out, Float(a.0), Float(a.1), Float(b.0), Float(b.1), h)
                i += 2
            }
        }
        return out
    }

    // MARK: photo text box (Android onSnapshot)

    static func annotate(_ shot: UIImage, _ text: String) -> UIImage {
        let size = shot.size
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = shot.scale
        return UIGraphicsImageRenderer(size: size, format: fmt).image { _ in
            shot.draw(at: .zero)
            let k = size.width / 1080          // Android: 28 px text per 1080 px width
            let font = Theme.regular(28 * k)
            let p = Project.shared
            var lines = ["IRON AXIS TENDON AR   \(p.projectName)   \(p.level)"]
            lines += text.split(separator: "\n").map(String.init).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            lines.append(p.alignNote)
            lines.append(Stamp.dateTime(Date()))
            let lh = 36 * k
            let boxH = lh * CGFloat(lines.count) + 24 * k
            UIColor(white: 1, alpha: 230 / 255).setFill()
            UIRectFill(CGRect(x: 0, y: size.height - boxH, width: size.width, height: boxH))
            var y = size.height - boxH + 12 * k
            for l in lines {
                (l as NSString).draw(at: CGPoint(x: 20 * k, y: y), withAttributes: [.font: font, .foregroundColor: UIColor.black])
                y += lh
            }
        }
    }
}

/// SceneKit geometry helpers. Materials are unlit, double-sided and drawn on top (no depth test), like the GL overlay.
enum Overlay {
    static func material(_ color: UIColor, _ alpha: CGFloat) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = color
        m.transparency = alpha
        m.isDoubleSided = true
        m.readsFromDepthBuffer = false
        m.writesToDepthBuffer = false
        m.blendMode = .alpha
        return m
    }

    static func triangles(_ v: [SCNVector3], _ color: UIColor, alpha: CGFloat) -> SCNNode? {
        if v.isEmpty { return nil }
        let src = SCNGeometrySource(vertices: v)
        let el = SCNGeometryElement(indices: (0..<Int32(v.count)).map { $0 }, primitiveType: .triangles)
        let g = SCNGeometry(sources: [src], elements: [el])
        g.materials = [material(color, alpha)]
        return SCNNode(geometry: g)
    }

    static func lines(_ v: [SCNVector3], _ color: UIColor, alpha: CGFloat) -> SCNNode? {
        if v.isEmpty { return nil }
        let src = SCNGeometrySource(vertices: v)
        let el = SCNGeometryElement(indices: (0..<Int32(v.count)).map { $0 }, primitiveType: .line)
        let g = SCNGeometry(sources: [src], elements: [el])
        g.materials = [material(color, alpha)]
        return SCNNode(geometry: g)
    }

    /// A flat strip of half-width h along one segment (two triangles), as in the Android ribbons().
    static func segment(_ out: inout [SCNVector3], _ x1: Float, _ z1: Float, _ x2: Float, _ z2: Float, _ h: Float) {
        let dx = x2 - x1, dz = z2 - z1
        let len = (dx * dx + dz * dz).squareRoot()
        if len < 1e-6 { return }
        let nx = -dz / len * h, nz = dx / len * h
        out += [SCNVector3(x1 + nx, 0, z1 + nz), SCNVector3(x1 - nx, 0, z1 - nz), SCNVector3(x2 + nx, 0, z2 + nz),
                SCNVector3(x2 + nx, 0, z2 + nz), SCNVector3(x1 - nx, 0, z1 - nz), SCNVector3(x2 - nx, 0, z2 - nz)]
    }

    /// A cross of arm length r drawn as thin strips (Metal draws 1-pixel lines only).
    static func cross(_ out: inout [SCNVector3], _ x: Float, _ z: Float, _ r: Float) {
        segment(&out, x - r, z, x + r, z, 0.008)
        segment(&out, x, z - r, x, z + r, 0.008)
    }
}
