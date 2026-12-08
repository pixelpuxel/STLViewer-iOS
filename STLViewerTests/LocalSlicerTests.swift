import XCTest
@testable import STLViewer

final class LocalSlicerTests:XCTestCase {
    @MainActor private func verifyPrintPackage(_ slicer:LocalSlicer,gcode:URL,printer:String?=nil) throws {
        let url=try XCTUnwrap(slicer.printPackage)
        let package=try BambuPrintPackage.read(url,expectedGCode:gcode)
        try package.validateConfiguration(XCTUnwrap(slicer.printConfiguration))
        XCTAssertEqual(package.plate,1)
        if let printer {XCTAssertEqual(package.printer,printer)}
        XCTAssertEqual(package.sha256.count,64);XCTAssertFalse(package.filaments.isEmpty)
        let archive=try ModelArchive(data:Data(contentsOf:url))
        XCTAssertEqual(archive.entries.keys.filter {$0.hasSuffix(".gcode")},["Metadata/plate_1.gcode"])
        XCTAssertFalse(archive.entries.keys.contains {$0.hasPrefix("3D/Objects/")})
        let root=try XMLTree.parse(archive.read("3D/3dmodel.model"))
        XCTAssertTrue(root.child("resources")?.all("object").isEmpty ?? true,"A transport package must not upload the original project meshes.")
        XCTAssertEqual(try ModelLoader.load(url:url).format,"G-CODE")
        try package.verifyUnchanged()
    }
    @MainActor func testSTLOBJAndZIPCreatePlacedToolpathsWithoutChangingOriginals() async throws {
        let overrides=["machine_start_gcode":"G90\nM83\n","machine_end_gcode":"M400\n","brim_width":"0","skirt_loops":"0","enable_prime_tower":"0"]
        for (name,ext) in [("STL-Slicing-Test","stl"),("OBJ-Slicing-Test","obj"),("OBJ-Slicing-Test","zip")] {
            let source=try XCTUnwrap(Bundle(for:Self.self).url(forResource:name,withExtension:ext,subdirectory:"SlicingFixtures"))
            let original=try Data(contentsOf:source)
            let slicer=LocalSlicer();defer {slicer.cleanup()}
            await slicer.inspect(source);XCTAssertNil(slicer.error);XCTAssertEqual(slicer.project?.hasProfile,false)
            let output=try await slicer.slice(source,profile:"bambu-lab-x1-carbon-0-4-nozzle",plate:0,overrides:overrides)
            let model=try ModelLoader.load(url:output)
            XCTAssertGreaterThan(model.layers,5)
            XCTAssertGreaterThan(model.bounds.0.x,100);XCTAssertLessThan(model.bounds.1.x,145)
            XCTAssertLessThan(model.bounds.1.z,3)
            XCTAssertEqual(try Data(contentsOf:source),original)
            try verifyPrintPackage(slicer,gcode:output,printer:"Bambu Lab X1 Carbon")
        }
    }
    @MainActor func testLayerHeightOverrideChangesActualSlicingAndInvalidSettingFails() async throws {
        let source=try XCTUnwrap(Bundle(for:Self.self).url(forResource:"STL-Slicing-Test",withExtension:"stl",subdirectory:"SlicingFixtures"))
        let slicer=LocalSlicer();defer {slicer.cleanup()}
        await slicer.inspect(source)
        let profile="bambu-lab-x1-carbon-0-4-nozzle"
        let normal=try await slicer.slice(source,profile:profile,plate:0,overrides:["layer_height":"0.2"])
        let normalLayers=try ModelLoader.load(url:normal).layers
        let fine=try await slicer.slice(source,profile:profile,plate:0,overrides:["layer_height":"0.1"])
        XCTAssertGreaterThan(try ModelLoader.load(url:fine).layers,normalLayers)
        do {_ = try await slicer.slice(source,profile:profile,plate:0,overrides:["layer_height":"-2"]);XCTFail("Invalid layer height must never produce a completed job.")} catch {XCTAssertFalse(error is CancellationError)}
    }
    func testNativeSettingsCatalogContainsEffectiveProfileValues() async throws {
        let defaults=try await SlicerConfiguration.load(source:nil,profile:"",plate:0)
        XCTAssertGreaterThan(defaults.count,400)
        let options=try await SlicerConfiguration.load(source:nil,profile:"bambu-lab-x1-carbon-0-4-nozzle",plate:0)
        XCTAssertGreaterThan(options.count,400)
        XCTAssertEqual(options.first(where:{$0.key=="nozzle_diameter"})?.value,"0.4")
        XCTAssertTrue(options.contains(where:{$0.key=="layer_height" && $0.editable}))
        XCTAssertEqual(options.first(where:{$0.key=="post_process"})?.editable,false)
    }
    @MainActor func testRealLocalEngineCreatesGCodeAndKeepsSource() async throws {
        let source=try XCTUnwrap(Bundle(for:Self.self).url(forResource:"Slicing-Test",withExtension:"3mf",subdirectory:"SlicingFixtures"))
        let original=try Data(contentsOf:source)
        let slicer=LocalSlicer();defer {slicer.cleanup()}
        await slicer.inspect(source)
        XCTAssertNil(slicer.error)
        let info=try XCTUnwrap(slicer.project)
        XCTAssertFalse(info.hasProfile);XCTAssertEqual(info.plates.count,1)
        let result=try await slicer.slice(source,profile:"bambu-lab-x1-carbon-0-4-nozzle",plate:0)
        let data=try Data(contentsOf:result),text=String(decoding:data,as:UTF8.self)
        XCTAssertGreaterThan(data.count,1000)
        XCTAssertTrue(text.contains("G1"));XCTAssertTrue(text.contains("FEATURE:"))
        let model=try ModelLoader.load(url:result)
        XCTAssertEqual(model.format,"G-CODE");XCTAssertGreaterThan(model.layers,1)
        XCTAssertGreaterThan(model.parts.reduce(0){$0+$1.vertices.count},20)
        XCTAssertEqual(try Data(contentsOf:source),original)
        XCTAssertEqual(try GCodeExport.read(source:result).data,data)
        try verifyPrintPackage(slicer,gcode:result)
        let package=try XCTUnwrap(slicer.printPackage)
        let configuration=try XCTUnwrap(slicer.printConfiguration)
        let store=ViewerStore();store.open([source],persist:false)
        for _ in 0..<200 {if !store.busy {break};try await Task.sleep(nanoseconds:50_000_000)}
        try await store.acceptSlice(result,package:package,configuration:configuration,from:source)
        let saved=try XCTUnwrap(store.generatedPrintPackage)
        let savedConfiguration=try XCTUnwrap(store.generatedPrintConfiguration)
        defer {try? FileManager.default.removeItem(at:saved.deletingLastPathComponent())}
        slicer.cleanup()
        XCTAssertFalse(FileManager.default.fileExists(atPath:package.path))
        XCTAssertTrue(store.recent.contains(saved))
        let persisted=try BambuPrintPackage.read(saved,expectedGCode:try XCTUnwrap(store.generatedGCode))
        try persisted.validateConfiguration(savedConfiguration)
        XCTAssertFalse(store.recent.contains(savedConfiguration),"A metadata-only transport companion must not appear as an openable model.")
        XCTAssertEqual(persisted.gcodeSHA256,BambuPrintPackage.digest(data))
        XCTAssertEqual(try ModelLoader.load(url:saved).format,"G-CODE")
        var changed=try Data(contentsOf:saved);changed.append(0)
        try changed.write(to:saved)
        XCTAssertThrowsError(try persisted.verifyUnchanged(),"A modified on-disk job must never be dispatched using an old approval.")
    }
    @MainActor func testProjectSupportsSurviveSlicing() async throws {
        let source=try XCTUnwrap(Bundle(for:Self.self).url(forResource:"Stuetzen-Slicing-Test",withExtension:"3mf",subdirectory:"SlicingFixtures"))
        let slicer=LocalSlicer();defer {slicer.cleanup()}
        await slicer.inspect(source)
        XCTAssertNil(slicer.error);XCTAssertEqual(slicer.project?.hasProfile,true)
        let result=try await slicer.slice(source,profile:"",plate:0)
        let model=try ModelLoader.load(url:result)
        XCTAssertTrue(model.parts.contains(where:{$0.isSupport}),"The actual engine must generate support paths for the overhang.")
    }
    @MainActor func testMultiNozzlePrinterProfilesCreateToolpathsOffline() async throws {
        let source=try XCTUnwrap(Bundle(for:Self.self).url(forResource:"Slicing-Test",withExtension:"3mf",subdirectory:"SlicingFixtures"))
        let slicer=LocalSlicer();defer {slicer.cleanup()}
        await slicer.inspect(source)
        for model in ["H2C", "H2D", "X2D"] {
            let profile=try XCTUnwrap(slicer.profiles.first(where:{$0.name == "Bambu Lab \(model) 0.4 nozzle"}))
            let output=try await slicer.slice(source,profile:profile.id,plate:0)
            XCTAssertGreaterThan(try ModelLoader.load(url:output).layers,1)
            try verifyPrintPackage(slicer,gcode:output,printer:"Bambu Lab \(model)")
        }
    }
    @MainActor func testSelectedSecondPlateKeepsLocalPrinterCoordinates() async throws {
        let source=try XCTUnwrap(Bundle(for:Self.self).url(forResource:"Mehrplatten-Slicing-Test",withExtension:"3mf",subdirectory:"SlicingFixtures"))
        let slicer=LocalSlicer();defer {slicer.cleanup()}
        await slicer.inspect(source)
        XCTAssertNil(slicer.error);XCTAssertEqual(slicer.project?.plates.count,2)
        let output=try await slicer.slice(source,profile:"",plate:1)
        let model=try ModelLoader.load(url:output)
        XCTAssertGreaterThan(model.layers,1)
        XCTAssertGreaterThan(model.bounds.0.x,100)
        XCTAssertLessThan(model.bounds.1.x,150)
        XCTAssertLessThan(model.bounds.1.x-model.bounds.0.x,10)
        try verifyPrintPackage(slicer,gcode:output)
    }
    @MainActor func testPrivateRealBambuProjectAndSlicedArchive() async throws {
        let documents=FileManager.default.urls(for:.documentDirectory,in:.userDomainMask)[0]
        for name in ["Private-QA-Bambu-Projekt.3mf","Private-QA-Bambu-Gesliced.3mf"] {
            let source=documents.appendingPathComponent(name)
            guard FileManager.default.fileExists(atPath:source.path) else {throw XCTSkip("Optional private Bambu QA files have not been seeded on this Simulator.")}
            let original=try Data(contentsOf:source)
            let slicer=LocalSlicer();defer {slicer.cleanup()}
            await slicer.inspect(source)
            XCTAssertNil(slicer.error)
            XCTAssertEqual(slicer.project?.hasProfile,true)
            let output=try await slicer.slice(source,profile:"",plate:0)
            let loaded=try ModelLoader.load(url:output)
            XCTAssertGreaterThan(loaded.layers,5)
            XCTAssertGreaterThan(Set(loaded.parts.map {[$0.color.x,$0.color.y,$0.color.z]}).count,1,"The real two-colour Bambu project must retain multiple filament colours.")
            try verifyPrintPackage(slicer,gcode:output)
            XCTAssertEqual(try Data(contentsOf:source),original)
        }
    }
    @MainActor func testCancelledJobCannotCreateGCode() async throws {
        let source=try XCTUnwrap(Bundle(for:Self.self).url(forResource:"Slicing-Test",withExtension:"3mf",subdirectory:"SlicingFixtures"))
        let slicer=LocalSlicer();defer {slicer.cleanup()}
        await slicer.inspect(source)
        let task=Task {try await slicer.slice(source,profile:"bambu-lab-x1-carbon-0-4-nozzle",plate:0)}
        task.cancel()
        do {_ = try await task.value;XCTFail("Cancelled slicing must not complete.")} catch is CancellationError {} catch {XCTFail(error.localizedDescription)}
    }
}
