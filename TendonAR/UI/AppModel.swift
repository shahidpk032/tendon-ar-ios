import SwiftUI
import UniformTypeIdentifiers
import AVFoundation
import ARKit

/// Screen state + the MainActivity logic (loading, roles, layers, units, reference picks, PDF, info).
final class AppModel: ObservableObject {
    let p = Project.shared
    let store = DrawingStore.standard()
    private let prefs = UserDefaults.standard

    @Published var duct: String { didSet { applyInputs() } }
    @Published var clear: String { didSet { applyInputs() } }
    @Published var slab: String { didSet { applyInputs() } }
    @Published var projectName: String { didSet { applyInputs() } }
    @Published var level: String { didSet { applyInputs() } }

    @Published var overlayOpen = false { didSet { if !overlayOpen { pickMode = 0 } } }
    @Published var pickMode = 0
    @Published var revision = 0
    @Published var fitToken = 0
    @Published var busy: String?
    @Published var recents: [URL] = []
    @Published var toast: String?
    @Published var showAR = false
    @Published var importerRole: DxfRole?
    @Published var layerSheet: LayerSheet?

    private var toastWork: DispatchWorkItem?
    private var incoming: [URL] = []
    private var incomingWork: DispatchWorkItem?

    struct LayerSheet: Identifiable {
        let id = UUID()
        let dir: Character
        let raw: RawDxf
    }

    struct Prepared {
        let displayName: String
        let raw: RawDxf
        let suggested: DxfRole?
    }

    init() {
        duct = prefs.string(forKey: "duct") ?? "75"
        clear = prefs.string(forKey: "clear") ?? "100"
        slab = prefs.string(forKey: "slab") ?? ""
        projectName = prefs.string(forKey: "project") ?? ""
        level = prefs.string(forKey: "level") ?? ""
        applyInputs()
        refreshRecents()
    }

    // MARK: inputs

    func applyInputs() {
        p.ductW = Double(duct.trimmingCharacters(in: .whitespaces)).flatMap { $0 > 0 ? $0 : nil } ?? 75
        p.clearance = Double(clear.trimmingCharacters(in: .whitespaces)).flatMap { $0 >= 0 ? $0 : nil } ?? 100
        p.slabT = Double(slab.trimmingCharacters(in: .whitespaces)).flatMap { $0 > 0 ? $0 : nil } ?? 0
        p.projectName = projectName.trimmingCharacters(in: .whitespaces)
        p.level = level.trimmingCharacters(in: .whitespaces)
        prefs.set(duct, forKey: "duct"); prefs.set(clear, forKey: "clear"); prefs.set(slab, forKey: "slab")
        prefs.set(p.projectName, forKey: "project"); prefs.set(p.level, forKey: "level")
    }

    func showToast(_ t: String) {
        toastWork?.cancel()
        toast = t
        let w = DispatchWorkItem { [weak self] in self?.toast = nil }
        toastWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.5, execute: w)
    }

    func changed(fit: Bool = false) {
        revision += 1
        if fit { fitToken += 1 }
    }

    // MARK: words on screen

    var jobText: String {
        let s = [projectName, level].map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: ", ")
        return s.isEmpty ? "Iron Axis" : s
    }

    private func raw(_ role: DxfRole) -> RawDxf? {
        switch role {
        case .x: return p.rawX
        case .y: return p.rawY
        case .ga: return p.rawGa
        }
    }

    func fileName(_ role: DxfRole) -> String? { raw(role)?.name }

    private func lines(_ role: DxfRole, _ r: RawDxf) -> String {
        let n: String
        switch role {
        case .x: n = "\(p.count("X")) tendon lines"
        case .y: n = "\(p.count("Y")) tendon lines"
        case .ga: n = "\(r.polys.count) lines"
        }
        return "\(n), \(p.unitName(p.factorOf(r)))"
    }

    func fileDetail(_ role: DxfRole, _ title: String) -> String {
        guard let r = raw(role) else { return "No file yet" }
        return "\(title), \(lines(role, r))"
    }

    var statusText: String {
        var sb = ""
        for (role, title) in [(DxfRole.x, "X tendons"), (DxfRole.y, "Y tendons"), (DxfRole.ga, "GA plan")] {
            if let r = raw(role) { sb += "\(title): \(r.name)\n\(lines(role, r))\n" }
        }
        if sb.isEmpty { sb = "No drawings added\n" }
        else if !p.profiles.isEmpty { sb += "Profile values read: \(p.profiles.count)\n" }
        return sb + pointsText
    }

    /// What to do next on the plan, then the picked points and the distance between them.
    var pointsText: String {
        if p.tendons.isEmpty { return "Add a tendon DXF on the Drawings tab first" }
        if p.refA == nil && p.refB == nil { return "Pick A and B: two spots you can find on the slab, at least 2 m apart" }
        var sb = p.refA.map { "A at \($0.0.f0), \($0.1.f0)" } ?? "Now pick A"
        sb += "\n" + (p.refB.map { "B at \($0.0.f0), \($0.1.f0)" } ?? "Now pick B")
        if p.refA != nil && p.refB != nil {
            let n = p.markCount
            sb += "\nA to B \(p.abDistance().f0) mm, " + (n == 1 ? "1 point checked" : "\(n) points checked")
        }
        return sb
    }

    var unitText: String { ["Auto", "mm", "m"][p.unitMode] }

    var layerText: String {
        var parts: [String] = []
        if p.rawX != nil { parts.append("\(p.layersX.count) in X") }
        if p.rawY != nil { parts.append("\(p.layersY.count) in Y") }
        return parts.isEmpty ? "None" : parts.joined(separator: ", ")
    }

    func when(_ f: URL) -> String {
        let d = (try? f.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        return d.map { Stamp.recent($0) } ?? ""
    }

    // MARK: actions

    func chooseUnits() {
        Dialogs.list("Drawing units", items: ["Auto", "mm", "m"]) { [weak self] i in
            guard let self = self, i != self.p.unitMode else { return }
            self.p.unitMode = i
            self.p.refA = nil; self.p.refB = nil
            self.p.rebuild()
            self.changed(fit: true)
            self.showToast("Units changed. Pick A and B again")
        }
    }

    func startPick(_ n: Int) {
        if p.tendons.isEmpty { showToast("Load a tendon DXF first"); return }
        pickMode = n
        showToast("Tap point \(n == 1 ? "A" : "B") on the plan. It snaps to the nearest corner or tendon end")
    }

    func picked(_ which: Int, _ x: Double, _ y: Double) {
        if which == 1 { p.refA = (x, y) } else { p.refB = (x, y) }
        pickMode = 0
        changed()
    }

    func startAr() {
        applyInputs()
        if p.tendons.isEmpty { showToast("Load the X and/or Y tendon DXF first") }
        else if p.refA == nil || p.refB == nil { showToast("Pick reference points A and B on the plan first") }
        else if p.abDistance() < 2000 {
            showToast("A and B are only \(p.abDistance().f0) mm apart. Pick points at least 2 m apart, further is better")
        } else { showAR = true }
    }

    func clearMarks() {
        if p.markCount == 0 { showToast("No points to clear"); return }
        Dialogs.alert("Clear checked points?", "All \(p.markCount) marked points will be removed.", [
            .init(title: "Cancel", style: .cancel),
            .init(title: "Clear", style: .destructive) { [weak self] in self?.p.clearMarks(); self?.changed() }
        ])
    }

    func layers() {
        var files: [(Character, RawDxf)] = []
        if let x = p.rawX { files.append(("X", x)) }
        if let y = p.rawY { files.append(("Y", y)) }
        if files.isEmpty { showToast("Load a tendon DXF first"); return }
        Dialogs.list("Which file?", items: files.map { "\($0.0) tendons, \($0.1.name)" }) { [weak self] i in
            self?.layerSheet = LayerSheet(dir: files[i].0, raw: files[i].1)
        }
    }

    func setLayers(_ dir: Character, _ set: Set<String>) {
        if dir == "X" { p.layersX = set } else { p.layersY = set }
        p.rebuild()
        changed(fit: true)
    }

    func pdf() {
        applyInputs()
        if p.tendons.isEmpty { showToast("Load a tendon DXF first"); return }
        do {
            let url = try Report.buildPdf()
            showToast(Report.pdfSavedMessage)
            Dialogs.share(url)
        } catch {
            Dialogs.alert("PDF could not be created", error.localizedDescription)
        }
    }

    func diagnostics() {
        let info = Bundle.main.infoDictionary ?? [:]
        let v = info["CFBundleShortVersionString"] as? String ?? "?"
        let b = info["CFBundleVersion"] as? String ?? "?"
        let cam: String
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: cam = "granted"
        case .notDetermined: cam = "not asked yet"
        default: cam = "not granted"
        }
        var sb = "Tendon AR \(v)  (\(b))\n"
        sb += "Bundle: \(Bundle.main.bundleIdentifier ?? "-")\n"
        sb += "Device: \(UIDevice.current.model) (\(Self.machine()))\n"
        sb += "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)\n"
        sb += "Camera permission: \(cam)\n"
        sb += "ARKit world tracking: \(ARWorldTrackingConfiguration.isSupported ? "supported" : "not supported")\n"
        sb += "Ads: \(AdsConfig.stateText)\n\n"
        sb += statusText + "\n\n" + Report.hold
        Dialogs.alert("App info", sb)
    }

    private static func machine() -> String {
        var s = utsname(); uname(&s)
        return withUnsafePointer(to: &s.machine) { $0.withMemoryRebound(to: CChar.self, capacity: 1) { String(cString: $0) } }
    }

    // MARK: loading (Files picker)

    func load(_ role: DxfRole, url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let name = url.lastPathComponent.isEmpty ? "drawing.dxf" : url.lastPathComponent
        let data: Data
        do { data = try Self.readAll(url) } catch { showDxfError(error); return }
        do { try store.save(name, data) } catch { /* keep going without a local copy */ }
        parseAsync(name, data) { [weak self] raw in self?.applyRaw(role, raw) }
    }

    static func readAll(_ url: URL) throws -> Data {
        var err: NSError?
        var out: Data?
        var inner: Error?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [.withoutChanges], error: &err) { u in
            do { out = try Data(contentsOf: u) } catch { inner = error }
        }
        if let d = out, !d.isEmpty { return d }
        if let d = try? Data(contentsOf: url), !d.isEmpty { return d }
        throw DxfError("cannot open the file (\(out?.count ?? 0) bytes). \(inner?.localizedDescription ?? err?.localizedDescription ?? "") " +
                       "From WhatsApp, open the chat, tap the DXF, then Share and pick Tendon AR.")
    }

    private func parseAsync(_ name: String, _ data: Data, then: @escaping (RawDxf) -> Void) {
        busy = "Reading drawing"
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try DxfImport.parse(name: name, data: data) }
            DispatchQueue.main.async { [weak self] in
                self?.busy = nil
                switch result {
                case .success(let raw): then(raw)
                case .failure(let e): self?.refreshRecents(); self?.showDxfError(e)
                }
            }
        }
    }

    func showDxfError(_ e: Error) { Dialogs.alert("Could not read DXF", e.localizedDescription) }

    func applyRaw(_ role: DxfRole, _ raw: RawDxf) {
        switch role {
        case .x: p.rawX = raw; p.layersX = p.defaultLayers(raw)
        case .y: p.rawY = raw; p.layersY = p.defaultLayers(raw)
        case .ga: p.rawGa = raw
        }
        p.rebuild()
        changed(fit: true)
        refreshRecents()
    }

    // MARK: recents

    func refreshRecents() { recents = store.list() }

    func showAllRecents() {
        let files = store.list()
        if files.isEmpty { showToast("No saved drawings yet. Share a DXF from WhatsApp or add one above."); return }
        Dialogs.list("Recent drawings", items: files.map { "\($0.lastPathComponent), \(when($0))" }, extra: [.init(title: "Close", style: .cancel)]) { [weak self] i in
            self?.openRecent(files[i])
        }
    }

    func openRecent(_ file: URL) {
        guard let data = try? Data(contentsOf: file) else { showDxfError(DxfError("cannot open \(file.lastPathComponent)")); return }
        parseAsync(file.lastPathComponent, data) { [weak self] raw in
            self?.showRoleDialog(Prepared(displayName: file.lastPathComponent, raw: raw, suggested: DxfImport.suggestRole(raw.layers)))
        }
    }

    // MARK: incoming ("Open in" / share sheet / Files tap)

    func receive(_ url: URL) {
        incoming.append(url)
        incomingWork?.cancel()
        let w = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            let urls = self.incoming
            self.incoming.removeAll()
            self.importURLs(urls)
        }
        incomingWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: w)
    }

    func importURLs(_ urls: [URL]) {
        busy = "Receiving drawing"
        let store = self.store
        DispatchQueue.global(qos: .userInitiated).async {
            var ok: [Prepared] = []
            var errors: [String] = []
            for url in urls {
                let scoped = url.startAccessingSecurityScopedResource()
                defer {
                    if scoped { url.stopAccessingSecurityScopedResource() }
                    if url.path.contains("/Documents/Inbox/") { try? FileManager.default.removeItem(at: url) }
                }
                let name = url.lastPathComponent.isEmpty ? "drawing.dxf" : url.lastPathComponent
                let mime = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType
                if !DxfImport.shouldAttemptImport(name: name, mime: mime) {
                    errors.append(DxfImport.notDxfMessage(name, mime: mime)); continue
                }
                do {
                    let data = try AppModel.readAll(url)
                    if !DxfImport.looksLikeDxfBytes(data) {
                        errors.append(DxfImport.notDxfMessage(name, mime: mime, because: "The file is not a readable DXF.")); continue
                    }
                    try? store.save(name, data)
                    let raw = try DxfImport.parse(name: name, data: data)
                    ok.append(Prepared(displayName: raw.name.isEmpty ? name : raw.name, raw: raw, suggested: DxfImport.suggestRole(raw.layers)))
                } catch {
                    errors.append("\(name): \(error.localizedDescription)")
                }
            }
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                self.busy = nil
                self.refreshRecents()
                if ok.isEmpty {
                    Dialogs.alert("Could not open that file", errors.isEmpty ? DxfImport.notDxfMessage(nil) : errors.joined(separator: "\n\n"))
                } else if ok.count == 1 {
                    self.showRoleDialog(ok[0], errors)
                } else {
                    self.showMultiConfirm(ok, errors)
                }
            }
        }
    }

    private func roleLabels(_ suggested: DxfRole?) -> [String] {
        DxfRole.allCases.map { $0 == suggested ? "\($0.label)  (suggested)" : $0.label }
    }

    func showRoleDialog(_ item: Prepared, _ errors: [String] = []) {
        Dialogs.list("Use \(item.displayName) as:", errors.isEmpty ? nil : errors.joined(separator: "\n\n"),
                     items: roleLabels(item.suggested)) { [weak self] i in
            self?.applyRaw(DxfRole.allCases[i], item.raw)
        }
    }

    private func pickRole(_ name: String, _ current: DxfRole?, then: @escaping (DxfRole) -> Void) {
        Dialogs.list("Use \(name) as:", items: roleLabels(current), delay: 0.35) { i in then(DxfRole.allCases[i]) }
    }

    func showMultiConfirm(_ items: [Prepared], _ errors: [String]) {
        var roles = items.map { $0.suggested }
        func body() -> String {
            var sb = "These files will be loaded:\n"
            for (i, it) in items.enumerated() { sb += "\n• \(it.displayName)  →  \(roles[i]?.label ?? "choose a role")" }
            if !errors.isEmpty { sb += "\n\nSkipped:\n" + errors.map { "• \($0)" }.joined(separator: "\n") }
            return sb
        }
        func present(_ delay: Double) {
            let ready = roles.allSatisfy { $0 != nil }
            Dialogs.alert("Open drawings", body(), [
                .init(title: ready ? "Load" : "Choose roles") { [weak self] in
                    if ready {
                        for (i, it) in items.enumerated() { self?.applyRaw(roles[i]!, it.raw) }
                    } else if let idx = roles.firstIndex(where: { $0 == nil }) {
                        self?.pickRole(items[idx].displayName, roles[idx]) { r in roles[idx] = r; present(0.35) }
                    }
                },
                .init(title: "Change") { [weak self] in
                    Dialogs.list("Change which file?", items: items.map { $0.displayName },
                                 extra: [.init(title: "Back", style: .cancel) { present(0.35) }], delay: 0.35) { i in
                        self?.pickRole(items[i].displayName, roles[i]) { r in roles[i] = r; present(0.35) }
                    }
                },
                .init(title: "Cancel", style: .cancel)
            ], delay: delay)
        }
        present(0)
    }
}

/// UTType for DXF (declared in Info.plist as an imported type).
extension UTType {
    static let dxf = UTType(importedAs: "com.autodesk.dxf", conformingTo: .data)
}
