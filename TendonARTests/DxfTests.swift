import XCTest
import Foundation
#if canImport(TendonAR)
@testable import TendonAR
#else
@testable import TendonCore
#endif

/// Ported from the Android unit tests (DxfReaderTest, DxfRobustnessTest, RamConceptDxfTest, DxfImportTest, ProjectTest).
final class DxfTests: XCTestCase {

    private func g(_ items: Any...) -> String { items.map { "\($0)" }.joined(separator: "\n") }

    private func wrap(_ body: String, header: String = "") -> String {
        var h = g(0, "SECTION", 2, "HEADER", 9, "$ACADVER", 1, "AC1032", 9, "$INSUNITS", 70, 4)
        if !header.isEmpty { h += "\n" + header }
        return h + "\n" + g(0, "ENDSEC", 0, "SECTION", 2, "ENTITIES") + "\n" + body + "\n" + g(0, "ENDSEC", 0, "EOF")
    }

    private func parse(_ s: String, _ name: String = "t.dxf") throws -> RawDxf {
        try DxfReader.read(name: name, data: Data(s.utf8))
    }

    private static let fixtures = URL(fileURLWithPath: #filePath).resolvingSymlinksInPath().deletingLastPathComponent().appendingPathComponent("Fixtures")

    private func fixture(_ name: String) throws -> Data { try Data(contentsOf: DxfTests.fixtures.appendingPathComponent(name)) }

    // MARK: DxfReader

    func testReadsUnitsLinesPolylinesCircleAndText() throws {
        let body = g(0, "LINE", 8, "TENDONS", 10, "0.0", 20, "0.0", 11, "1000.0", 21, "0.0",
                     0, "LWPOLYLINE", 8, "TENDONS", 70, 0, 90, 3, 10, 0, 20, 100, 10, 500, 20, 100, 10, 500, 20, 400,
                     0, "CIRCLE", 8, "COLS", 10, 200, 20, 200, 40, 50,
                     0, "TEXT", 8, "PROFILES", 10, 100, 20, 50, 1, "CL 150",
                     0, "MTEXT", 8, "PROFILES", 10, 200, 20, 50, 1, "120*")
        let raw = try parse(wrap(body))
        XCTAssertEqual(raw.insUnits, 4)
        XCTAssertEqual(raw.polys.count, 3)
        XCTAssertEqual(raw.polys[1].pts.count, 6)
        XCTAssertTrue(raw.polys[2].closed)
        XCTAssertEqual(raw.texts.count, 2)
        XCTAssertEqual(raw.texts[0].text, "CL 150")
        XCTAssertEqual(raw.layers, ["COLS", "TENDONS"])
        XCTAssertEqual(raw.autoFactor(), 1.0)
    }

    func testBlankHeaderValuesDoNotDesync() throws {
        let extra = g(9, "$DIMBLK", 1, "", 9, "$DIMPOST", 1, "")
        let raw = try parse(wrap(g(0, "LINE", 8, "TENDONS", 10, 0, 20, 0, 11, 100, 21, 0), header: extra))
        XCTAssertEqual(raw.insUnits, 4)
        XCTAssertEqual(raw.polys.count, 1)
        XCTAssertEqual(raw.polys[0].pts[2], 100.0)
    }

    func testCrlfAndPaddedGroupCodes() throws {
        let dxf = "  0\r\nSECTION\r\n  2\r\nENTITIES\r\n  0\r\nLINE\r\n  8\r\nT\r\n 10\r\n1\r\n 20\r\n2\r\n 11\r\n3\r\n 21\r\n4\r\n  0\r\nENDSEC\r\n  0\r\nEOF\r\n"
        let raw = try parse(dxf)
        XCTAssertEqual(raw.polys.count, 1)
        XCTAssertEqual(raw.polys[0].pts[0], 1.0)
        XCTAssertEqual(raw.polys[0].pts[3], 4.0)
    }

    func testTruncatedFileStillFlushesLastEntity() throws {
        let dxf = g(0, "SECTION", 2, "ENTITIES", 0, "LINE", 8, "T", 10, 0, 20, 0, 11, 5, 21, 5)
        XCTAssertEqual(try parse(dxf).polys.count, 1)
    }

    func testArcIsTessellated() throws {
        let raw = try parse(wrap(g(0, "ARC", 8, "T", 10, 0, 20, 0, 40, 10, 50, 0, 51, 90)))
        let p = raw.polys[0].pts
        XCTAssertGreaterThanOrEqual(p.count, 16)
        XCTAssertLessThan(abs(p[0] - 10), 0.2); XCTAssertLessThan(abs(p[1]), 0.2)
        XCTAssertLessThan(abs(p[p.count - 2]), 0.2); XCTAssertLessThan(abs(p[p.count - 1] - 10), 0.2)
    }

    func testSplineUsesFitPoints() throws {
        let raw = try parse(wrap(g(0, "SPLINE", 8, "T", 71, 3, 11, 0, 21, 0, 11, 10, 21, 5, 11, 20, 21, 0)))
        XCTAssertEqual(raw.polys[0].pts.count, 6)
        XCTAssertEqual(raw.polys[0].pts[4], 20.0)
    }

    func testSplineControlPointsAreEvaluated() throws {
        let raw = try parse(wrap(g(0, "SPLINE", 8, "T", 71, 2, 10, 0, 20, 0, 10, 50, 20, 100, 10, 100, 20, 0)))
        let p = raw.polys[0].pts
        XCTAssertGreaterThan(p.count, 20)
        XCTAssertLessThan(abs(p[0]), 0.01)
        XCTAssertLessThan(abs(p[p.count - 2] - 100), 0.5)
    }

    func testInsertExpandsBlockWithTransform() throws {
        let dxf = g(0, "SECTION", 2, "BLOCKS", 0, "BLOCK", 2, "TICK", 10, 0, 20, 0,
                    0, "LINE", 8, 0, 10, 0, 20, 0, 11, 10, 21, 0, 0, "ENDBLK", 0, "ENDSEC",
                    0, "SECTION", 2, "ENTITIES", 0, "INSERT", 8, "TENDONS", 2, "TICK", 10, 100, 20, 50, 41, 2, 42, 1, 50, 0,
                    0, "ENDSEC", 0, "EOF")
        let raw = try parse(dxf)
        XCTAssertEqual(raw.polys.count, 1)
        let p = raw.polys[0]
        XCTAssertEqual(p.layer, "TENDONS")
        XCTAssertEqual(p.pts[0], 100, accuracy: 0.001)
        XCTAssertEqual(p.pts[1], 50, accuracy: 0.001)
        XCTAssertEqual(p.pts[2], 120, accuracy: 0.001)
        XCTAssertEqual(p.pts[3], 50, accuracy: 0.001)
    }

    func testOldStylePolylineVertices() throws {
        let raw = try parse(wrap(g(0, "POLYLINE", 8, "T", 66, 1, 70, 1, 0, "VERTEX", 8, "T", 10, 0, 20, 0,
                                   0, "VERTEX", 8, "T", 10, 10, 20, 0, 0, "VERTEX", 8, "T", 10, 10, 20, 10, 0, "SEQEND")))
        XCTAssertEqual(raw.polys.count, 1)
        XCTAssertEqual(raw.polys[0].pts.count, 6)
        XCTAssertTrue(raw.polys[0].closed)
    }

    func testWindows1252Fallback() throws {
        let s = g(0, "SECTION", 2, "ENTITIES", 0, "LINE", 8, "CAF#", 10, 0, 20, 0, 11, 1, 21, 0, 0, "ENDSEC", 0, "EOF")
        let data = Data(Array(s.utf8).map { $0 == UInt8(ascii: "#") ? 0xC9 : $0 }) // 0xC9 = É in Windows-1252
        XCTAssertNil(String(data: data, encoding: .utf8))
        let raw = try DxfReader.read(name: "t.dxf", data: data)
        XCTAssertEqual(raw.polys[0].layer, "CAFÉ")
    }

    func testBinaryDxfIsRejectedClearly() {
        var d = Data("AutoCAD Binary DXF\r\n".utf8); d.append(contentsOf: [0x1A, 0, 0, 0])
        XCTAssertThrowsError(try DxfReader.read(name: "t.dxf", data: d)) { e in
            XCTAssertTrue(e.localizedDescription.lowercased().contains("binary"))
        }
    }

    func testEmptyBytesRejected() {
        XCTAssertThrowsError(try DxfReader.read(name: "t.dxf", data: Data())) { e in
            XCTAssertTrue(e.localizedDescription.contains("empty"))
        }
    }

    func testAutoFactorGuessesMetresWhenExtentIsSmall() throws {
        let raw = try parse(g(0, "SECTION", 2, "ENTITIES", 0, "LINE", 8, "T", 10, 0, 20, 0, 11, 12.5, 21, 8, 0, "ENDSEC", 0, "EOF"))
        XCTAssertEqual(raw.insUnits, 0)
        XCTAssertEqual(raw.autoFactor(), 1000.0)
    }

    // MARK: RAM Concept fixtures (real exports)

    func testRamConceptMeshInputIsGaFile() throws {
        let raw = try DxfReader.read(name: "mesh.dxf", data: try fixture("RAM_Concept_Mesh_Input.dxf"))
        XCTAssertEqual(raw.insUnits, 4)
        XCTAssertEqual(raw.layers, ["RAM_Concept_Mesh_Input"])
        XCTAssertEqual(raw.polys.count, 192)
        XCTAssertEqual(raw.texts.count, 21)
        XCTAssertEqual(Project().defaultLayers(raw), ["RAM_Concept_Mesh_Input"])
        XCTAssertEqual(DxfImport.suggestRole(raw.layers), .ga)
    }

    func testRamConceptLatitudeIsXTendons() throws {
        let raw = try DxfReader.read(name: "lat.dxf", data: try fixture("RAM_Concept_Manual_Latitude_Tendon.dxf"))
        XCTAssertEqual(raw.insUnits, 4)
        XCTAssertGreaterThanOrEqual(raw.polys.count, 1900)
        XCTAssertTrue(raw.layers.contains("RAM_Concept_Element"))
        XCTAssertEqual(Project().defaultLayers(raw), ["RAM_Concept_Manual_Latitude_Tendon"])
        XCTAssertGreaterThanOrEqual(raw.count("RAM_Concept_Manual_Latitude_Tendon"), 900)
        let (h, v) = lengthByDir(raw, "RAM_Concept_Manual_Latitude_Tendon")
        XCTAssertGreaterThan(h, v * 4)
        XCTAssertTrue(raw.texts.contains { $0.text.trimmingCharacters(in: .whitespaces) == "125" })
        XCTAssertEqual(DxfImport.suggestRole(raw.layers), .x)
    }

    func testRamConceptLongitudeIsYTendons() throws {
        let raw = try DxfReader.read(name: "long.dxf", data: try fixture("RAM_Concept_Manual_Longitude_Tendon.dxf"))
        XCTAssertGreaterThanOrEqual(raw.polys.count, 1800)
        XCTAssertEqual(Project().defaultLayers(raw), ["RAM_Concept_Manual_Longitude_Tendon"])
        XCTAssertGreaterThanOrEqual(raw.count("RAM_Concept_Manual_Longitude_Tendon"), 800)
        let (h, v) = lengthByDir(raw, "RAM_Concept_Manual_Longitude_Tendon")
        XCTAssertGreaterThan(v, h * 4)
        XCTAssertTrue(raw.texts.contains { $0.text.trimmingCharacters(in: .whitespaces) == "190" })
        XCTAssertEqual(DxfImport.suggestRole(raw.layers), .y)
    }

    private func lengthByDir(_ raw: RawDxf, _ layer: String) -> (Double, Double) {
        var h = 0.0, v = 0.0
        for p in raw.polys where p.layer == layer {
            var i = 0
            while i + 3 < p.pts.count {
                let dx = p.pts[i + 2] - p.pts[i], dy = p.pts[i + 3] - p.pts[i + 1]
                let len = hypot(dx, dy)
                if abs(dx) >= abs(dy) * 3 { h += len } else if abs(dy) >= abs(dx) * 3 { v += len }
                i += 2
            }
        }
        return (h, v)
    }

    // MARK: DxfImport

    func testImportRules() {
        XCTAssertTrue(DxfImport.hasDxfExtension("/a/b/Level.1.Plan.DXF"))
        XCTAssertFalse(DxfImport.hasDxfExtension("photo.jpg"))
        XCTAssertTrue(DxfImport.shouldAttemptImport(name: "x", mime: "application/octet-stream"))
        XCTAssertTrue(DxfImport.shouldAttemptImport(name: "x", mime: "image/vnd.dxf"))
        XCTAssertFalse(DxfImport.shouldAttemptImport(name: "x.pdf", mime: "application/pdf"))
        XCTAssertTrue(DxfImport.looksLikeDxfBytes(Data(g(0, "SECTION", 2, "HEADER").utf8)))
        XCTAssertFalse(DxfImport.looksLikeDxfBytes(Data("%PDF-1.4".utf8)))
        XCTAssertEqual(DxfImport.suggestRole(["Latitude Tendons"]), .x)
        XCTAssertEqual(DxfImport.suggestRole(["Longitude Tendons"]), .y)
        XCTAssertEqual(DxfImport.suggestRole(["Walls"]), .ga)
        XCTAssertNil(DxfImport.suggestRole(["Tendons"]))
        XCTAssertNil(DxfImport.suggestRole(["latitude", "longitude"]))
        XCTAssertEqual(DrawingStore.safeName("My plan (rev 2).dxf"), "My_plan_rev_2_.dxf")
        XCTAssertEqual(DrawingStore.safeName("plan"), "plan.dxf")
    }

    func testDrawingStoreKeepsNewestFirst() throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("ta-\(UUID().uuidString)")
        let store = DrawingStore(dir: dir)
        let a = try store.save("a.dxf", Data("1".utf8))
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -60)], ofItemAtPath: a.path)
        _ = try store.save("b.dxf", Data("2".utf8))
        _ = try store.save("a.dxf", Data("3".utf8))
        let names = store.list().map { $0.lastPathComponent }
        XCTAssertEqual(names.count, 3)
        XCTAssertEqual(names.last, "a.dxf")
        XCTAssertTrue(names.contains("a_2.dxf"))
        try? FileManager.default.removeItem(at: dir)
    }

    // MARK: Project

    private func sampleX() throws -> RawDxf {
        try parse(g(0, "SECTION", 2, "HEADER", 9, "$INSUNITS", 70, 4, 0, "ENDSEC", 0, "SECTION", 2, "ENTITIES",
                    0, "LINE", 8, "TENDONS", 10, 0, 20, 0, 11, 4000, 21, 0,
                    0, "TEXT", 8, "PROFILES", 10, 2000, 20, 0, 1, "CL 140", 0, "ENDSEC", 0, "EOF"))
    }

    func testProjectReadingsAndMarks() throws {
        let p = Project()
        let raw = try sampleX()
        p.rawX = raw
        p.layersX = p.defaultLayers(raw)
        p.rebuild()
        XCTAssertEqual(p.count("X"), 1)
        XCTAssertEqual(p.profiles.count, 1)
        XCTAssertEqual(p.profiles[0].value, 140)
        XCTAssertEqual(p.bounds()?[2], 4000)
        let keep = p.read(2000, 50)
        XCTAssertEqual(keep.near?.tendon.label, "X-1")
        XCTAssertEqual(keep.clear, 12.5, accuracy: 0.01)
        XCTAssertEqual(keep.status, Project.stKeep)
        XCTAssertEqual(keep.prof?.value, 140)
        XCTAssertEqual(p.read(2000, 200).status, Project.stClear)
        XCTAssertEqual(p.read(2000, 0).status, Project.stOn)
        p.refA = (0, 0); p.refB = (3000, 4000)
        XCTAssertEqual(p.abDistance(), 5000, accuracy: 0.01)
        p.slabT = 250
        let m = p.addMark(p.read(1000, 200))
        XCTAssertEqual(m.no, 1)
        XCTAssertTrue(m.profile.contains("140") && m.profile.contains("below top"))
        p.reset()
        let r = p.read(0, 0)
        XCTAssertNil(r.near)
        XCTAssertEqual(r.status, Project.stNone)
        XCTAssertTrue(r.clear.isNaN)
        XCTAssertEqual(p.profileText(r), "-")
    }

    func testAlignmentMathRoundTrips() {
        // Drawing A=(1000,2000) B=(6000,2000); world A=(0.5,-1) B rotated 30 deg.
        let ang = 30.0 * Double.pi / 180
        let al = Alignment(refA: (1000, 2000), refB: (6000, 2000), worldA: (0.5, -1.0),
                           worldB: (0.5 + 5 * cos(ang), -1.0 + 5 * sin(ang)), yA: 0, yB: 0.01)
        let d = al.toDrawing(0.5 + 5 * cos(ang), -1.0 + 5 * sin(ang))
        XCTAssertEqual(d.0, 6000, accuracy: 0.01)
        XCTAssertEqual(d.1, 2000, accuracy: 0.01)
        let w = al.toWorld(6000, 2000)
        XCTAssertEqual(w.0, 0.5 + 5 * cos(ang), accuracy: 1e-6)
        XCTAssertEqual(al.measuredMm, 5000, accuracy: 0.01)
        XCTAssertEqual(al.levelDiffMm, 10, accuracy: 0.01)
        XCTAssertFalse(al.warn)
    }
}
