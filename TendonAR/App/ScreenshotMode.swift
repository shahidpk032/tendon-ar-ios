import Foundation

/// Branch-only helper (ipad-screenshots): launches the app with sample drawings loaded for App Store screenshots.
/// Active only with the "-ta-screenshots" launch argument. Never merged to main.
enum ScreenshotMode {
    static let on = ProcessInfo.processInfo.arguments.contains("-ta-screenshots")

    static func load(into p: Project) {
        func raw(_ n: String) -> RawDxf? {
            guard let u = Bundle.main.url(forResource: n, withExtension: "dxf"), let d = try? Data(contentsOf: u) else { return nil }
            return try? DxfImport.parse(name: n + ".dxf", data: d)
        }
        p.reset()
        p.rawGa = raw("Sample_GA_plan")
        p.rawX = raw("Sample_X_tendons")
        p.rawY = raw("Sample_Y_tendons")
        if let x = p.rawX { p.layersX = p.defaultLayers(x) }
        if let y = p.rawY { p.layersY = p.defaultLayers(y) }
        p.projectName = "Sample slab"
        p.level = "Level 2"
        p.slabT = 250
        p.rebuild()
        p.refA = (0, 0)
        p.refB = (8000, 6000)
        for (x, y) in [(1500.0, 1500.0), (2060.0, 3000.0), (4000.0, 2000.0), (5500.0, 4500.0)] {
            p.addMark(p.read(x, y))
        }
    }
}
