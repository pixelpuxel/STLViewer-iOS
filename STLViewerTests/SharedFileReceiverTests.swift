import XCTest
import UniformTypeIdentifiers
@testable import STLViewer

final class SharedFileReceiverTests:XCTestCase {
    private let stl=Data("solid test\nfacet normal 0 0 1\nouter loop\nvertex 0 0 0\nvertex 20 0 0\nvertex 0 20 0\nendloop\nendfacet\nendsolid".utf8)
    private func receive(_ provider:NSItemProvider) async throws -> URL {
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        addTeardownBlock {try? FileManager.default.removeItem(at:folder)}
        return try await SharedFileReceiver.receive(provider,into:folder)
    }
    func testDataOnlySenderRetainsSuggestedSTLName() async throws {
        let provider=NSItemProvider()
        provider.suggestedName="ChatGPT-Keil.STL"
        provider.registerDataRepresentation(forTypeIdentifier:UTType.data.identifier,visibility:.all) {[stl] completion in completion(stl,nil);return nil}
        let file=try await receive(provider)
        XCTAssertEqual(file.lastPathComponent,"ChatGPT-Keil.STL")
        XCTAssertEqual(try Data(contentsOf:file),stl)
        XCTAssertEqual(try ModelLoader.load(url:file).triangleCount,1)
    }
    func testPreviewImageDoesNotMaskGenericSTLData() async throws {
        let provider=NSItemProvider();provider.suggestedName="ChatGPT-Datei.stl"
        let preview=Data(base64Encoded:"iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+a0yQAAAAASUVORK5CYII=")!
        provider.registerDataRepresentation(forTypeIdentifier:UTType.png.identifier,visibility:.all) {completion in completion(preview,nil);return nil}
        provider.registerDataRepresentation(forTypeIdentifier:UTType.data.identifier,visibility:.all) {[stl] completion in completion(stl,nil);return nil}
        let file=try await receive(provider)
        XCTAssertEqual(try Data(contentsOf:file),stl)
        XCTAssertEqual(try ModelLoader.load(url:file).triangleCount,1)
    }
    func testURLRepresentationDoesNotMaskActualSTLData() async throws {
        let provider=NSItemProvider();provider.suggestedName="Generiertes Modell.stl"
        provider.registerDataRepresentation(forTypeIdentifier:UTType.url.identifier,visibility:.all) {completion in completion(Data("https://example.invalid/chat".utf8),nil);return nil}
        provider.registerDataRepresentation(forTypeIdentifier:UTType.data.identifier,visibility:.all) {[stl] completion in completion(stl,nil);return nil}
        let file=try await receive(provider)
        XCTAssertEqual(try Data(contentsOf:file),stl)
    }
    func testFileURLItemReadsDocumentInsteadOfURLBytes() async throws {
        let source=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".stl")
        try stl.write(to:source);defer {try? FileManager.default.removeItem(at:source)}
        let provider=NSItemProvider(item:source as NSURL,typeIdentifier:UTType.fileURL.identifier)
        provider.suggestedName="Datei aus ChatGPT.stl"
        let file=try await receive(provider)
        XCTAssertEqual(file.lastPathComponent,"Datei aus ChatGPT.stl")
        XCTAssertEqual(try Data(contentsOf:file),stl)
    }
    func testOpaqueDataExportIsIdentifiedAsSTL() async throws {
        let provider=NSItemProvider();provider.suggestedName="export.tmp"
        provider.registerDataRepresentation(forTypeIdentifier:UTType.data.identifier,visibility:.all) {[stl] completion in completion(stl,nil);return nil}
        let file=try await receive(provider)
        XCTAssertEqual(file.pathExtension,"stl")
        XCTAssertEqual(try ModelLoader.load(url:file).triangleCount,1)
    }
}
