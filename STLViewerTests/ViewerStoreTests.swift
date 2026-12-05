import XCTest
@testable import STLViewer

final class ViewerStoreTests:XCTestCase {
    @MainActor func testGeneratedGCodeStaysSelectedForExportAfterModelSwitch() async throws {
        let source=try XCTUnwrap(Bundle(for:Self.self).url(forResource:"Slicing-Test",withExtension:"3mf",subdirectory:"SlicingFixtures"))
        let store=ViewerStore();store.open([source],persist:false)
        for _ in 0..<200 {if !store.busy {break};try await Task.sleep(nanoseconds:50_000_000)}
        XCTAssertNil(store.error)
        let path=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".gcode")
        let data=Data("M83\nG1 X0 Y0 Z0.2\nG1 X20 E1\nG1 Y20 E1\n".utf8)
        try data.write(to:path);defer {try? FileManager.default.removeItem(at:path);if let generated=store.generatedGCode {try? FileManager.default.removeItem(at:generated.deletingLastPathComponent())}}
        try await store.acceptSlice(path,from:source)
        XCTAssertEqual(store.plate,"Lokal geslict")
        let exported1=try await store.exportGCode();XCTAssertEqual(exported1.data,data)
        store.showPlate("Modell")
        XCTAssertEqual(store.model?.format,"3MF");XCTAssertFalse(store.canExportGCode)
        store.showPlate("Lokal geslict")
        for _ in 0..<200 {if !store.busy {break};try await Task.sleep(nanoseconds:50_000_000)}
        XCTAssertEqual(store.model?.format,"G-CODE")
        let exported2=try await store.exportGCode();XCTAssertEqual(exported2.data,data)
        XCTAssertEqual(store.source,source)
    }
    @MainActor func testOpeningOpaqueZIPKeepsArchiveExtensionAndReopens() async throws {
        let data=Data(base64Encoded:"UEsDBBQAAAAIACOsfl1D+W4qFgAAACAAAAAJAAAAbW9kZWwub2JqK1MwAEGuMgVDKG0AYnGlAUkjBWMuAFBLAQIUAxQAAAAIACOsfl1D+W4qFgAAACAAAAAJAAAAAAAAAAAAAACAAQAAAABtb2RlbC5vYmpQSwUGAAAAAAEAAQA3AAAAPQAAAAAA")!
        let source=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".tmp")
        try data.write(to:source)
        let store=ViewerStore()
        defer {
            try? FileManager.default.removeItem(at:source)
            if let saved=store.source,saved.path.contains("/Documents/Modelle/") {try? FileManager.default.removeItem(at:saved.deletingLastPathComponent())}
        }
        store.handleOpenURL(source)
        for _ in 0..<200 {if !store.busy {break};try await Task.sleep(nanoseconds:50_000_000)}
        XCTAssertFalse(store.busy);XCTAssertNil(store.error)
        let saved=try XCTUnwrap(store.source)
        XCTAssertEqual(saved.pathExtension,"zip")
        XCTAssertEqual(try Data(contentsOf:saved),data)
        XCTAssertEqual(try ModelLoader.load(url:saved).triangleCount,1)
        XCTAssertTrue(store.recent.contains(saved))
    }
}
