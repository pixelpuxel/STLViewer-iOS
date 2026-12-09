import XCTest
@testable import STLViewer

final class LocalSlicerTests:XCTestCase {
    @MainActor func testActualX2DToX1CResliceKeepsOriginalAndProducesNewMachineInstructions() async throws {
        let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
        defer {try? FileManager.default.removeItem(at:root)}
        let fixture=try XCTUnwrap(Bundle(for:Self.self).url(forResource:"STL-Slicing-Test",withExtension:"stl",subdirectory:"SlicingFixtures"))
        let source=root.appendingPathComponent("Profilwechsel-Test.stl"),bytes=try Data(contentsOf:fixture)
        try bytes.write(to:source)
        let slicer=LocalSlicer();defer {slicer.cleanup()}
        await slicer.inspect(source)
        let code=try await slicer.slice(source,profile:"bambu-lab-x2d-0-4-nozzle",plate:0,bedType:"Textured PEI Plate")
        let store=ViewerStore(library:root.appendingPathComponent("Library"));store.open([source],persist:false)
        for _ in 0..<200 {if !store.busy {break};try await Task.sleep(nanoseconds:50_000_000)}
        try await store.acceptSlice(code,package:XCTUnwrap(slicer.printPackage),configuration:XCTUnwrap(slicer.printConfiguration),from:source)
        let saved=try XCTUnwrap(store.generatedPrintPackage),oldBytes=try Data(contentsOf:saved)
        XCTAssertEqual(try BambuPrintPackage.read(saved).printer,"Bambu Lab X2D")
        try FileManager.default.removeItem(at:source)
        let record=try XCTUnwrap(SavedPrintTransport.restore(for:saved)),original=try XCTUnwrap(record.originalModel)
        XCTAssertEqual(try Data(contentsOf:original),bytes)
        let reslicer=LocalSlicer();defer {reslicer.cleanup()}
        await reslicer.inspect(original)
        let newCode=try await reslicer.slice(original,profile:"bambu-lab-x1-carbon-0-4-nozzle",plate:record.sourcePlate,bedType:"Textured PEI Plate")
        let plan=try BambuPrintPackage.read(XCTUnwrap(reslicer.printPackage),expectedGCode:newCode)
        XCTAssertEqual(plan.printer,"Bambu Lab X1 Carbon");XCTAssertEqual(plan.nozzles,["0.4"])
        XCTAssertEqual(try Data(contentsOf:saved),oldBytes,"A repair must reslice instead of relabelling the old executable file.")
        XCTAssertEqual(try Data(contentsOf:original),bytes)
        do {
            _=try await reslicer.slice(original,profile:"bambu-lab-x1-carbon-0-4-nozzle",plate:0,overrides:["printer_model":"Bambu Lab X2D"])
            XCTFail("Conflicting global machine overrides must not create an apparently compatible job.")
        } catch {XCTAssertFalse(error is CancellationError)}
    }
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
        if package.bed=="Default" || package.bed.isEmpty {
            XCTAssertThrowsError(try BambuDispatchDescriptor.read(package),"An unresolved bed must not be sent to a printer.")
        } else {
            let dispatch=try BambuDispatchDescriptor.read(package)
            XCTAssertEqual(dispatch.machine,package.printer)
            XCTAssertEqual(dispatch.filamentCount,package.filamentTypes.count)
            XCTAssertEqual(dispatch.nozzleIds.count,package.filamentTypes.count)
            XCTAssertEqual(dispatch.filaments.count,package.filaments.count)
        }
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
            if name.contains("Gesliced") {
                let directory=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                defer {try? FileManager.default.removeItem(at:directory)}
                let prepared=try BambuTransportBuilder.prepare(source:source,plate:1,directory:directory)
                let plan=try BambuPrintPackage.read(prepared.package,expectedGCode:prepared.gcode)
                try plan.validateConfiguration(prepared.configuration)
                XCTAssertGreaterThan(plan.filaments.count,1)
                XCTAssertEqual(try Data(contentsOf:source),original)
            }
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
    func testSavedTransportRejectsPathsOutsideItsLibraryFolder() throws {
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {try? FileManager.default.removeItem(at:folder)}
        let hidden=folder.appendingPathComponent(".transport")
        try FileManager.default.createDirectory(at:hidden,withIntermediateDirectories:true)
        let bytes=try JSONSerialization.data(withJSONObject:["gcode":"../outside.gcode","package":"Test.3mf","configuration":"config.3mf"])
        try bytes.write(to:hidden.appendingPathComponent("paths.json"))
        XCTAssertThrowsError(try SavedPrintTransport.restore(for:folder.appendingPathComponent("Test.3mf")))
    }
    func testImportedSecondPlateCreatesBoundTransportWithoutChangingSource() throws {
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        defer {try? FileManager.default.removeItem(at:folder)}
        let source=folder.appendingPathComponent("Mehrfarbig.3mf")
        let project:[String:Any]=["printer_model":"Bambu Lab X1 Carbon","curr_bed_type":"Textured PEI Plate","nozzle_diameter":["0.4"],"filament_type":["PLA","PLA"],"filament_colour":["#FF0000","#0000FF"]]
        let model="<config><object id=\"1\"/><plate><metadata key=\"plater_id\" value=\"1\"/><metadata key=\"gcode_file\" value=\"Metadata/plate_1.gcode\"/></plate><plate><metadata key=\"plater_id\" value=\"2\"/><metadata key=\"gcode_file\" value=\"Metadata/plate_2.gcode\"/><model_instance><metadata key=\"object_id\" value=\"1\"/></model_instance></plate></config>"
        let slice="<config><header/><plate><metadata key=\"index\" value=\"1\"/></plate><plate><metadata key=\"index\" value=\"2\"/><filament id=\"1\" type=\"PLA\" color=\"#FF0000\"/><filament id=\"2\" type=\"PLA\" color=\"#0000FF\"/></plate></config>"
        let selected=Data(";Selected plate 2\nG1 X12 Y34\n".utf8)
        var entries:[String:Data]=["Metadata/project_settings.config":try JSONSerialization.data(withJSONObject:project),"Metadata/model_settings.config":Data(model.utf8),"Metadata/slice_info.config":Data(slice.utf8),"Metadata/plate_1.gcode":Data("OTHER PLATE".utf8),"Metadata/plate_2.gcode":selected,"3D/3dmodel.model":Data("<model xmlns=\"http://schemas.microsoft.com/3dmanufacturing/core/2015/02\"><resources><object id=\"1\"/></resources><build><item objectid=\"1\"/></build></model>".utf8)]
        try ZIPWriter.write(entries,to:source)
        let original=try Data(contentsOf:source)
        let output=try BambuTransportBuilder.prepare(source:source,plate:2,directory:folder.appendingPathComponent("Prepared"))
        XCTAssertEqual(try Data(contentsOf:source),original)
        XCTAssertEqual(try Data(contentsOf:output.gcode),selected)
        let plan=try BambuPrintPackage.read(output.package,plate:2,expectedGCode:output.gcode)
        try plan.validateConfiguration(output.configuration)
        XCTAssertEqual(plan.filaments.map(\.color),["#FF0000","#0000FF"])
        let archive=try ModelArchive(data:Data(contentsOf:output.package))
        XCTAssertNil(archive.entries["Metadata/plate_1.gcode"])
        let metadata=try XMLTree.parse(archive.read("Metadata/model_settings.config"))
        XCTAssertTrue(metadata.all("object").isEmpty)
        XCTAssertTrue(try XCTUnwrap(metadata.child("plate")).all("model_instance").isEmpty)
        try SavedPrintTransport.save(gcode:output.gcode,package:output.package,configuration:output.configuration,plate:2)
        let restored=try XCTUnwrap(SavedPrintTransport.restore(for:output.package))
        XCTAssertEqual(restored.plate,2)
        XCTAssertEqual(restored.gcode,output.gcode)
        entries["Metadata/plate_2.gcode.md5"]=Data("WRONG CHECKSUM".utf8)
        let invalid=folder.appendingPathComponent("Invalid.3mf");try ZIPWriter.write(entries,to:invalid)
        XCTAssertThrowsError(try BambuTransportBuilder.prepare(source:invalid,plate:2,directory:folder.appendingPathComponent("Rejected")))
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
