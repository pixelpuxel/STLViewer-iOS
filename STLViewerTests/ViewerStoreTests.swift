import XCTest
@testable import STLViewer

final class ViewerStoreTests:XCTestCase {
    private func archive(in folder:URL,name:String="Original.3mf",extent:Int=20) throws ->URL {
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        let url=folder.appendingPathComponent(name)
        let settings:[String:Any]=["printer_model":"Bambu Lab X1 Carbon","curr_bed_type":"Textured PEI Plate","nozzle_diameter":["0.4"],"filament_type":["PLA"],"filament_colour":["#FF4050"]]
        let mesh="<model xmlns=\"http://schemas.microsoft.com/3dmanufacturing/core/2015/02\"><resources><object id=\"1\"><mesh><vertices><vertex x=\"0\" y=\"0\" z=\"0\"/><vertex x=\"\(extent)\" y=\"0\" z=\"0\"/><vertex x=\"0\" y=\"20\" z=\"0\"/></vertices><triangles><triangle v1=\"0\" v2=\"1\" v3=\"2\"/></triangles></mesh></object></resources><build><item objectid=\"1\"/></build></model>"
        try ZIPWriter.write(["3D/3dmodel.model":Data(mesh.utf8),"Metadata/project_settings.config":JSONSerialization.data(withJSONObject:settings),"Metadata/model_settings.config":Data("<config><plate><metadata key=\"plater_id\" value=\"1\"/><metadata key=\"gcode_file\" value=\"Metadata/plate_1.gcode\"/></plate></config>".utf8),"Metadata/slice_info.config":Data("<config><plate><metadata key=\"index\" value=\"1\"/><filament id=\"1\" type=\"PLA\" color=\"#FF4050\"/></plate></config>".utf8),"Metadata/plate_1.gcode":Data("M83\nG1 X0 Y0 Z0.2\nG1 X20 Y0 E1\nG1 X20 Y20 E1\n".utf8)],to:url)
        return url
    }
    @MainActor private func wait(_ store:ViewerStore) async throws {
        for _ in 0..<200 {if !store.busy {break};try await Task.sleep(nanoseconds:50_000_000)}
        XCTAssertFalse(store.busy);XCTAssertNil(store.error)
    }
    @MainActor func testImportedProjectRetainsGeometryWhenReopeningPreparedPrintFile() async throws {
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {try? FileManager.default.removeItem(at:folder)}
        let source=try archive(in:folder),bytes=try Data(contentsOf:source)
        let store=ViewerStore(library:folder);store.open([source],persist:false);try await wait(store)
        XCTAssertTrue(store.canSlice)
        store.showPlate("Metadata/plate_1.gcode");try await wait(store)
        await store.prepareImportedPrintTransport();XCTAssertNil(store.error)
        let package=try XCTUnwrap(store.generatedPrintPackage)
        let record=try XCTUnwrap(SavedPrintTransport.restore(for:package))
        XCTAssertNotNil(record.originalModel)
        try FileManager.default.removeItem(at:source)
        store.reopen(package);try await wait(store)
        let resolved=await store.resolveReslicingSource(),original=try XCTUnwrap(resolved)
        XCTAssertEqual(try Data(contentsOf:original),bytes)
        XCTAssertEqual(store.model?.format,"G-CODE")
    }
    @MainActor func testLegacyPrintFileRecoversOnlyAnUnambiguousExactLibraryProject() async throws {
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {try? FileManager.default.removeItem(at:folder)}
        let source=try archive(in:folder)
        let output=try BambuTransportBuilder.prepare(source:source,plate:1,directory:folder.appendingPathComponent("Legacy"))
        try SavedPrintTransport.save(gcode:output.gcode,package:output.package,configuration:output.configuration)
        let unchanged=try Data(contentsOf:output.package)
        let store=ViewerStore(library:folder);store.reopen(output.package);try await wait(store)
        XCTAssertNil(store.reslicingSource)
        let recovered=await store.resolveReslicingSource();XCTAssertEqual(recovered,source)
        XCTAssertEqual(store.model?.format,"G-CODE");XCTAssertEqual(try Data(contentsOf:output.package),unchanged)
        _=try archive(in:folder,name:"Different-Geometry.3mf",extent:30)
        let ambiguous=ViewerStore(library:folder);ambiguous.reopen(output.package);try await wait(ambiguous)
        let unresolved=await ambiguous.resolveReslicingSource();XCTAssertNil(unresolved)
        XCTAssertFalse(ambiguous.busy);XCTAssertEqual(try Data(contentsOf:output.package),unchanged)
    }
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
