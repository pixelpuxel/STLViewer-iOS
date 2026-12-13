import XCTest
import simd
@testable import STLViewer
final class ModelTests:XCTestCase {
    func testLargeCompressedArchiveStreamsModelAndIgnoresUnusedPlates() throws {
        let relative=URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent("STLViewerTests/SlicingFixtures/Large-Streaming.3mf")
        let url=FileManager.default.fileExists(atPath:relative.path) ? relative:Bundle(for:Self.self).url(forResource:"Large-Streaming",withExtension:"3mf",subdirectory:"SlicingFixtures")!
        let data=try Data(contentsOf:url),archive=try ModelArchive(data:data)
        XCTAssertTrue(data.count<30*1024*1024)
        XCTAssertTrue(archive.entries["3D/3dmodel.model"]!.size>256*1024*1024)
        XCTAssertTrue(archive.entries.values.reduce(0,{$0+$1.size})>768*1024*1024)
        XCTAssertThrowsError(try archive.read("Metadata/unused_plate.gcode"))
        let model=try ModelLoader.load(url:url)
        XCTAssertEqual(model.triangleCount,1)
        XCTAssertEqual(model.bounds.1,SIMD3<Float>(20,15,0))
        XCTAssertEqual(model.parts[0].colors[0],rgba("FF2255"))
    }
    func testCompact3MFGeometryBudgetAlsoCountsSeparateObjects() throws {
        let mesh="<mesh><vertices><vertex x=\"0\" y=\"0\" z=\"0\"/><vertex x=\"1\" y=\"0\" z=\"0\"/><vertex x=\"0\" y=\"1\" z=\"0\"/></vertices><triangles><triangle v1=\"0\" v2=\"1\" v3=\"2\"/></triangles></mesh>"
        let single="<model><resources><object id=\"1\">"+mesh+"</object></resources></model>"
        let root=try XMLTree.parse(InputStream(data:Data(single.utf8)),maximumVertices:3)
        XCTAssertEqual(root.meshPointCount,3);XCTAssertEqual(root.meshTriangleCount,1)
        let multiple="<model><resources><object id=\"1\">"+mesh+"</object><object id=\"2\">"+mesh+"</object></resources></model>"
        XCTAssertThrowsError(try XMLTree.parse(InputStream(data:Data(multiple.utf8)),maximumVertices:3))
    }
    func testCompact3MFMeshDoesNotBuildPerVertexXMLNodes() throws {
        let xml="<model><resources><object id=\"1\"><mesh><vertices><vertex x=\"0\" y=\"0\" z=\"0\"/><vertex x=\"1\" y=\"0\" z=\"0\"/><vertex x=\"0\" y=\"1\" z=\"0\"/></vertices><triangles><triangle v1=\"0\" v2=\"1\" v3=\"2\" p1=\"2\"/></triangles></mesh></object></resources></model>"
        let root=try XMLTree.parse(InputStream(data:Data(xml.utf8)))
        let mesh=root.child("resources")!.child("object")!.child("mesh")!
        XCTAssertEqual(mesh.mesh!.points.count,3);XCTAssertEqual(mesh.mesh!.triangles.count,1)
        XCTAssertTrue(mesh.child("vertices")!.children.isEmpty)
        XCTAssertTrue(mesh.child("triangles")!.children.isEmpty)
        XCTAssertEqual(mesh.mesh!.properties[0]?["p1"],"2")
        XCTAssertThrowsError(try XMLTree.parse(InputStream(data:Data(xml.replacingOccurrences(of:"x=\"0\"",with:"x=\"nan\"").utf8))))
    }
    func testStreamedArchiveChecksCRCBeforeParsingAndRemovesItsTemporaryFile() throws {
        let name="3D/3dmodel.model"
        var data=storedZIP([(name,Data("<model/>".utf8))])
        data[30+name.utf8.count+2] ^= 1
        var parsed=false
        XCTAssertThrowsError(try ModelArchive(data:data).withReadStream(name) {_ in parsed=true})
        XCTAssertFalse(parsed)
        let folder=FileManager.default.temporaryDirectory
        let before=Set(try FileManager.default.contentsOfDirectory(atPath:folder.path).filter {$0.hasPrefix("STLViewer-XML-")})
        let archive=try ModelArchive(data:storedZIP([(name,Data("<model/>".utf8))]))
        let tag=try archive.withReadStream(name) {try XMLTree.parse($0).tag}
        XCTAssertEqual(tag,"model")
        let after=Set(try FileManager.default.contentsOfDirectory(atPath:folder.path).filter {$0.hasPrefix("STLViewer-XML-")})
        XCTAssertEqual(before,after)
    }
    func testSharedImportSurvivesExtensionCleanupAndPreservesMaterials() throws {
        let fm=FileManager.default
        let root=fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {try? fm.removeItem(at:root)}
        let source=root.appendingPathComponent("ExtensionTemporary")
        try fm.createDirectory(at:source,withIntermediateDirectories:true)
        let obj=source.appendingPathComponent("Geteiltes Modell.obj"),mtl=source.appendingPathComponent("Farbe.mtl")
        try "mtllib Farbe.mtl\nv 0 0 0\nv 1 0 0\nv 0 1 0\nusemtl rot\nf 1 2 3".write(to:obj,atomically:true,encoding:.utf8)
        try "newmtl rot\nKd 1 0 0".write(to:mtl,atomically:true,encoding:.utf8)
        let inbox=root.appendingPathComponent("Group"),library=root.appendingPathComponent("Documents/Modelle")
        let id=try SharedImportInbox.stage(files:[obj,mtl],primary:obj,root:inbox)
        XCTAssertEqual(try SharedImportInbox.identifier(from:SharedImportInbox.link(for:id)),id)
        try fm.removeItem(at:source)
        let files=try SharedImportInbox.receive(into:library,id:id,root:inbox)
        XCTAssertEqual(files.count,1)
        let material=files[0].deletingLastPathComponent().appendingPathComponent("Farbe.mtl")
        let model=try ModelLoader.load(url:files[0],companions:[files[0],material])
        XCTAssertEqual(model.triangleCount,1)
        XCTAssertEqual(model.parts[0].colors[0],SIMD4<Float>(1,0,0,1))
        XCTAssertEqual(try SharedImportInbox.receive(into:library,id:id,root:inbox).count,0)
        XCTAssertEqual(try Data(contentsOf:material),Data("newmtl rot\nKd 1 0 0".utf8))
    }
    func testSharedUppercaseSTLOpensAndRemainsInLibrary() throws {
        let fm=FileManager.default
        let root=fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {try? fm.removeItem(at:root)}
        try fm.createDirectory(at:root,withIntermediateDirectories:true)
        let source=root.appendingPathComponent("Senden-an-Pruefung.STL")
        let data=Data("solid QA\nfacet normal 0 0 1\nouter loop\nvertex 0 0 0\nvertex 20 0 0\nvertex 0 20 0\nendloop\nendfacet\nendsolid QA".utf8)
        try data.write(to:source)
        let inbox=root.appendingPathComponent("AppGroup"),library=root.appendingPathComponent("Library")
        let id=try SharedImportInbox.stage(files:[source],primary:source,root:inbox)
        try fm.removeItem(at:source)
        let received=try SharedImportInbox.receive(into:library,id:SharedImportInbox.identifier(from:SharedImportInbox.link(for:id)),root:inbox)
        XCTAssertEqual(received.count,1)
        XCTAssertEqual(try Data(contentsOf:received[0]),data)
        let model=try ModelLoader.load(url:received[0])
        XCTAssertEqual(model.triangleCount,1)
        XCTAssertEqual(model.bounds.1.x,20)
        XCTAssertEqual(try SharedImportInbox.receive(into:library,id:id,root:inbox).count,0)
        XCTAssertEqual(try ModelLoader.load(url:received[0]).triangleCount,1)
    }
    func testSharedImportRejectsUnsafeLinksAndManifestPaths() throws {
        XCTAssertThrowsError(try SharedImportInbox.identifier(from:URL(string:"stlviewer://import?id=../../secret")!))
        XCTAssertThrowsError(try SharedImportInbox.identifier(from:URL(string:"https://import?id=00000000-0000-0000-0000-000000000000")!))
        let fm=FileManager.default,root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {try? fm.removeItem(at:root)}
        let batch=root.appendingPathComponent("Incoming").appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at:batch,withIntermediateDirectories:true)
        try Data(#"{"primary":"../escape.stl","files":["../escape.stl"]}"#.utf8).write(to:batch.appendingPathComponent("manifest.json"))
        XCTAssertThrowsError(try SharedImportInbox.receive(into:root.appendingPathComponent("Library"),root:root))
        XCTAssertFalse(fm.fileExists(atPath:root.appendingPathComponent("Library").path))
    }
    func testASCIIAndBinarySTL() throws {
        let text="solid test\nfacet normal 0 0 1\nouter loop\nvertex 0 0 0\nvertex 10 0 0\nvertex 0 10 0\nendloop\nendfacet\nendsolid"
        XCTAssertEqual(try ModelLoader.stl(Data(text.utf8)).triangleCount,1)
        var data=Data(repeating:0,count:84);data[80]=1
        for f:Float in [0,0,1,0,0,0,10,0,0,0,10,0] {var n=f.bitPattern.littleEndian;withUnsafeBytes(of:&n) {data.append(contentsOf:$0)}}
        data.append(contentsOf:[0,0]);XCTAssertEqual(try ModelLoader.stl(data).bounds.1.x,10)
        XCTAssertThrowsError(try ModelLoader.stl(Data("bad".utf8)))
    }
    func testOBJMaterialsVertexColorsNegativeIndicesAndFan() throws {
        let obj="v 0 0 0 1 0 0\nv 1 0 0 0 1 0\nv 1 1 0 0 0 1\nv 0 1 0 1 1 0\nusemtl red\nf -4 -3 -2 -1"
        let model=try ModelLoader.obj(obj,materials:ModelLoader.parseMTL("newmtl red\nKd 1 0 0"))
        XCTAssertEqual(model.triangleCount,2);XCTAssertEqual(model.parts[0].colors[0],SIMD4(1,0,0,1))
        XCTAssertThrowsError(try ModelLoader.obj("v 0 0 0\nf 1 2 3",materials:[:]))
    }
    func testGCodeFooterColoursApplyBeforePathsAndKeepFilamentIdentity() throws {
        let code="M83\nT0\nG1 X10 E1\nT1\nG1 Y10 E1\n; filament_colour = #FF0000;#0000FF\n"
        let model=try GCodeReader.read(code)
        XCTAssertEqual(model.parts.count,2)
        XCTAssertEqual(model.parts[0].color,rgba("FF0000"));XCTAssertEqual(model.parts[1].color,rgba("0000FF"))
        XCTAssertEqual(model.parts.map(\.filament),[0,1])
    }
    func testArchivePaletteColoursGCodeWithoutInlineColours() throws {
        let archive=try ModelArchive(data:storedZIP([
            ("Metadata/plate_1.gcode",Data("M83\nT1\nG1 X10 E1\n".utf8)),
            ("Metadata/project_settings.config",Data(##"{"filament_colour":["#FF0000","#1234FF"]}"##.utf8))]))
        let model=try GCodeReader.readArchive(archive,path:"Metadata/plate_1.gcode")
        XCTAssertEqual(model.parts[0].color,rgba("1234FF"))
        XCTAssertEqual(model.filamentPalette,[1:rgba("1234FF")])
    }
    func testSameColourFilamentsKeepSeparateIdentity() throws {
        let triangle="<mesh><vertices><vertex x=\"0\" y=\"0\" z=\"0\"/><vertex x=\"1\" y=\"0\" z=\"0\"/><vertex x=\"0\" y=\"1\" z=\"0\"/></vertices><triangles><triangle v1=\"0\" v2=\"1\" v3=\"2\" paint_color=\"8\"/></triangles></mesh>"
        let xml="<model><resources><object id=\"1\">"+triangle+"</object></resources><build><item objectid=\"1\"/></build></model>"
        let archive=try ModelArchive(data:storedZIP([
            ("3D/3dmodel.model",Data(xml.utf8)),
            ("Metadata/project_settings.config",Data(##"{"filament_colour":["#FF0000","#FF0000"]}"##.utf8))]))
        let model=try ThreeMFReader.read(archive)
        XCTAssertEqual(model.parts[0].vertexFilaments,[1,1,1])
        XCTAssertEqual(Set(model.filamentPalette.keys),[1])
    }
    func testSupportStructureRoleIsVisibleAndFilterable() throws {
        let model=try GCodeReader.read("M83\nG1 X1 E1\n;TYPE:Support structure\nG1 Y1 E1\n")
        XCTAssertTrue(model.parts.contains(where:{$0.isSupport}))
        XCTAssertEqual(model.parts.filter {$0.isVisible(layer:99,showSupports:false)}.count,1)
    }
    func testGCodeModesRetractionsToolsAndArcs() throws {
        let code="G21\nG90\nM82\nG1 X0 Y0 Z0.2\nG1 X10 E1\nG1 X20 E0.5\nT1\nM83\nG1 X30 E1\nG91\nG1 Y10 E1\nG90\nG3 X20 Y10 I-5 J0 E1"
        let model=try GCodeReader.read(code)
        XCTAssertEqual(model.layers,1)
        XCTAssertGreaterThan(model.parts.reduce(0){$0+$1.vertices.count},8)
        XCTAssertEqual(model.parts[0].vertices.last?.x,10)
        XCTAssertEqual(model.parts[1].vertices.last?.x,20)
        XCTAssertNotEqual(model.parts[0].color,model.parts[1].color)
    }
    func testCompactGCodeAndUnits() throws {
        let model=try GCodeReader.read("G20\nM83\nG1X1Y0E1\nG1X2Y0E1")
        XCTAssertEqual(model.parts[0].vertices.last!.x,50.8,accuracy:0.01)
    }
    func testBambuPaintSubdivision() throws {
        let tri:[SIMD3<Float>]=[SIMD3(0,0,0),SIMD3(2,0,0),SIMD3(0,2,0)]
        let whole=try PaintSelector.decode("8",triangle:tri)
        XCTAssertEqual(whole[0].state,2)
        let split=try PaintSelector.decode("481",triangle:tri)
        XCTAssertEqual(split.count,2)
        XCTAssertEqual(split[0].state,2)
        XCTAssertEqual(split[0].points[0],SIMD3(1,1,0))
        XCTAssertEqual(split[1].state,1)
        XCTAssertThrowsError(try PaintSelector.decode("1",triangle:tri))
    }
    func testFullCircleAndMalformedCoordinates() throws {
        let model=try GCodeReader.read("M83\nG1 X10 Y0\nG2 I-5 J0 E1")
        XCTAssertGreaterThan(model.parts[0].vertices.count,20)
        XCTAssertThrowsError(try GCodeReader.read("G1 X9999999999999999999999999999999999999 E1"))
    }
    func testTransformOrder() {
        let t=ThreeMFReader.transform("1 0 0 0 1 0 0 0 1 10 20 30")
        XCTAssertEqual(t*SIMD4<Float>(1,2,3,1),SIMD4<Float>(11,22,33,1))
    }
    func test3MFComponentsColorsAndZIPCRC() throws {
        let root="<model unit=\"centimeter\"><resources><object id=\"2\"><components><component objectid=\"1\" p:path=\"/3D/Objects/part.model\" transform=\"1 0 0 0 1 0 0 0 1 5 0 0\"/></components></object></resources><build><item objectid=\"2\"/></build></model>"
        let part="<model><resources><basematerials id=\"4\"><base displaycolor=\"#FF0000\"/></basematerials><object id=\"1\" pid=\"4\" pindex=\"0\"><mesh><vertices><vertex x=\"0\" y=\"0\" z=\"0\"/><vertex x=\"1\" y=\"0\" z=\"0\"/><vertex x=\"0\" y=\"1\" z=\"0\"/></vertices><triangles><triangle v1=\"0\" v2=\"1\" v3=\"2\"/></triangles></mesh></object></resources></model>"
        let zip=storedZIP([("3D/3dmodel.model",Data(root.utf8)),("3D/Objects/part.model",Data(part.utf8))])
        let archive=try ModelArchive(data:zip),model=try ThreeMFReader.read(archive)
        XCTAssertEqual(model.triangleCount,1);XCTAssertEqual(model.bounds.0.x,50);XCTAssertEqual(model.parts[0].colors[0],SIMD4(1,0,0,1))
        var corrupt=zip;corrupt[50] ^= 1
        XCTAssertThrowsError(try ModelArchive(data:corrupt).read("3D/3dmodel.model"))
        XCTAssertThrowsError(try ModelArchive(data:Data(repeating:0,count:40)))
    }
    func testSupportRolesPreserveModelPathsLayersAndExport() throws {
        let code="M83\nG1 X0 Y0 Z0.2\n; FEATURE: Outer wall\nG1 X20 E1\n; FEATURE: Support\nG1 Y20 E1\n; FEATURE: Support interface\nG1 X0 E1\n; FEATURE: Prime tower\nG1 Y0 E1\nG1 Z0.4\n ;TYPE:Support material interface\nG1 X20 E1\n;TYPE:External perimeter\nG1 Y20 E1\n"
        let model=try GCodeReader.read(code)
        XCTAssertEqual(model.layers,2)
        XCTAssertEqual(model.parts.filter {$0.isSupport}.reduce(0){$0+$1.vertices.count},6)
        XCTAssertEqual(model.parts.filter {$0.isVisible(layer:2,showSupports:false)}.reduce(0){$0+$1.vertices.count},6)
        XCTAssertEqual(model.parts.filter {$0.isVisible(layer:1,showSupports:false)}.reduce(0){$0+$1.vertices.count},4)
        let fm=FileManager.default,root=fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at:root,withIntermediateDirectories:true);defer {try? fm.removeItem(at:root)}
        let data=Data(code.utf8),first="Metadata/plate_1.gcode",second="Metadata/plate_2.gcode"
        let source=root.appendingPathComponent("Gesliced.3mf")
        let other=Data("; second plate\r\nM400\r\n".utf8)
        try storedZIP([(first,data),(second,other)]).write(to:source)
        XCTAssertEqual(try GCodeExport.read(source:source,plate:first).data,data)
        XCTAssertEqual(try GCodeExport.read(source:source,plate:second).data,other)
        XCTAssertEqual(try GCodeExport.read(source:source,plate:second).filename,"plate_2.gcode")
        XCTAssertThrowsError(try GCodeExport.read(source:source))
        XCTAssertThrowsError(try GCodeExport.read(source:source,plate:"Metadata/missing.gcode"))
        let gcode=root.appendingPathComponent("Druck.gco");try data.write(to:gcode)
        XCTAssertEqual(try GCodeExport.read(source:gcode).data,data)
        XCTAssertEqual(try GCodeExport.read(source:gcode).filename,"Druck.gcode")
    }
    func testRealBambuProjectAndSlicedArchive() throws {
        let workspace=URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let folder=workspace.appendingPathComponent("Exports/DruckWerk/T-Stuecke-2026-11-04/Einzelplatten/kurz-rot-schwarz-03")
        guard FileManager.default.fileExists(atPath:folder.path) else {throw XCTSkip("Lokale Bambu-Referenzdateien fehlen.")}
        let model=try ModelLoader.load(url:folder.appendingPathComponent("T-Stueck-kurz-rot-schwarz-03-Projekt.3mf"))
        XCTAssertGreaterThan(model.triangleCount,1000);XCTAssertGreaterThan(model.parts.count,1)
        let archive=try ModelArchive(data:Data(contentsOf:folder.appendingPathComponent("T-Stueck-kurz-rot-schwarz-03-Gesliced.3mf")))
        let paths=archive.entries.keys.filter {$0.hasSuffix(".gcode")};XCTAssertFalse(paths.isEmpty)
        let toolpath=try GCodeReader.read(String(decoding:archive.read(paths.sorted()[0]),as:UTF8.self))
        XCTAssertGreaterThan(toolpath.layers,1);XCTAssertFalse(toolpath.parts.isEmpty)
    }
    func testOBJZIPNestedTextureCoordinatesAndMaterialPersistence() throws {
        let obj="mtllib ../materials/Mesh Paint.mtl\nv 0 0 0\nv 20 0 0\nv 20 20 0\nv 0 20 0\nvt 0 0\nvt 1 0\nvt 1 1\nvt 0 1\nusemtl paint\nf -4/-4 -3/-3 -2/-2 -1/-1"
        let mtl="newmtl paint\nKd 0.8 0.9 1\nmap_Kd -s 2 3 1 -o 0.25 0.5 0 -clamp on \"../textures/checker board.png\""
        let png=Data(base64Encoded:"iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAIAAAD91JpzAAAAFElEQVR4nGP4z8DAAMIM////ZwAAHu8E/KPItPcAAAAASUVORK5CYII=")!
        let zip=storedZIP([("project/models/model.obj",Data(obj.utf8)),("project/materials/Mesh Paint.mtl",Data(mtl.utf8)),("project/textures/checker board.png",png)])
        let fm=FileManager.default,root=fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {try? fm.removeItem(at:root)}
        try fm.createDirectory(at:root,withIntermediateDirectories:true)
        let source=root.appendingPathComponent("Textur-Test.ZIP");try zip.write(to:source)
        let id=try SharedImportInbox.stage(files:[source],primary:source,root:root.appendingPathComponent("Group"))
        try fm.removeItem(at:source)
        let saved=try SharedImportInbox.receive(into:root.appendingPathComponent("Library"),id:id,root:root.appendingPathComponent("Group"))
        let model=try ModelLoader.load(url:saved[0]),part=model.parts[0]
        XCTAssertEqual(model.triangleCount,2)
        XCTAssertEqual(part.textureImage?.width,2)
        XCTAssertEqual(part.textureImage?.height,2)
        XCTAssertEqual(part.textureCoordinates.count,6)
        XCTAssertEqual(part.textureCoordinates[0],SIMD2<Float>(0.25,0.5))
        XCTAssertEqual(part.textureCoordinates[2],SIMD2<Float>(2.25,3.5))
        XCTAssertEqual(part.color,SIMD4<Float>(0.8,0.9,1,1))
        XCTAssertEqual(part.textureClamped,true)
        XCTAssertEqual(model.warnings,[])
        XCTAssertEqual(try ModelLoader.load(url:saved[0]).parts[0].textureImage?.width,2)
    }
    func testOBJMTLWithoutImageAndMissingImageFallback() throws {
        let obj="mtllib color.mtl\nv 0 0 0\nv 1 0 0\nv 0 1 0\nusemtl red\nf 1 2 3"
        let data=Data("newmtl red\nKd 1 0 0".utf8)
        let model=try OBJReader.read(obj,source:"model.obj",readAsset:{$0=="color.mtl" ? data:nil})
        XCTAssertEqual(model.parts[0].color,SIMD4<Float>(1,0,0,1));XCTAssertEqual(model.warnings,[])
        let missing=try OBJReader.read(obj,source:"model.obj",readAsset:{$0=="color.mtl" ? Data("newmtl red\nKd 1 0 0\nmap_Kd missing.png".utf8):nil})
        XCTAssertEqual(missing.parts[0].color,SIMD4<Float>(1,0,0,1));XCTAssertEqual(missing.warnings.count,1)
        XCTAssertEqual(OBJReader.path("../../secret",relativeTo:"model.obj"),nil)
        XCTAssertEqual(OBJReader.path("https://example.com/image.png",relativeTo:"model.obj"),nil)
        XCTAssertThrowsError(try ModelLoader.obj("v 0 0 0\nv 1 0 0\nv 0 1 0\nvt 0 0\nf 1/2 2/1 3/1",materials:[:]))
    }
    func testSharedFilenameRetainsSTLSenderNameAndInfersOpaqueExports() throws {
        let ascii=Data("solid test\nfacet normal 0 0 1\nouter loop\nvertex 0 0 0\nvertex 1 0 0\nvertex 0 1 0\nendloop\nendfacet\nendsolid".utf8)
        XCTAssertEqual(ImportFileName.resolve(suggested:"ChatGPT-Modell.STL",temporary:"export.tmp",typeExtension:nil,prefix:ascii,totalBytes:ascii.count),"ChatGPT-Modell.STL")
        XCTAssertEqual(ImportFileName.resolve(suggested:"Mein Modell",temporary:"export.tmp",typeExtension:nil,prefix:ascii,totalBytes:ascii.count),"Mein Modell.stl")
        XCTAssertEqual(ImportFileName.resolve(suggested:nil,temporary:"opaque.tmp",typeExtension:nil,prefix:ascii,totalBytes:ascii.count),"opaque.stl")
        XCTAssertEqual(ImportFileName.inferredExtension(Data("not a model".utf8)),nil)
        let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".tmp")
        defer {try? FileManager.default.removeItem(at:root)}
        try ascii.write(to:root)
        XCTAssertEqual(try ModelLoader.load(url:root).triangleCount,1)
    }
    private func storedZIP(_ files:[(String,Data)]) -> Data {
        var result=Data(),central=Data()
        func u16(_ n:Int)->Data {Data([UInt8(n&255),UInt8((n>>8)&255)])}
        func u32(_ n:Int)->Data {u16(n&65535)+u16((n>>16)&65535)}
        func crc(_ data:Data)->Int {var crc:UInt32=0xffffffff;for b in data {crc ^= UInt32(b);for _ in 0..<8 {crc=(crc>>1)^((crc&1)>0 ? 0xedb88320:0)}};return Int(crc^0xffffffff)}
        for (name,data) in files {
            let n=Data(name.utf8),offset=result.count,c=crc(data)
            for chunk in [u32(0x04034b50),u16(20),u16(0),u16(0),u32(0),u32(c),u32(data.count),u32(data.count),u16(n.count),u16(0),n,data] {result.append(chunk)}
            for chunk in [u32(0x02014b50),u16(20),u16(20),u16(0),u16(0),u32(0),u32(c),u32(data.count),u32(data.count),u16(n.count),u16(0),u16(0),u16(0),u16(0),u32(0),u32(offset),n] {central.append(chunk)}
        }
        let offset=result.count;result += central
        for chunk in [u32(0x06054b50),u16(0),u16(0),u16(files.count),u16(files.count),u32(central.count),u32(offset),u16(0)] {result.append(chunk)}
        return result
    }
}
