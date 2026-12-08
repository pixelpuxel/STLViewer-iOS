import Foundation
import SceneKit
import CoreGraphics
import simd

struct MeshPart {
    var name: String
    var vertices: [SIMD3<Float>]
    var colors: [SIMD4<Float>] = []
    var color = SIMD4<Float>(0.17, 0.85, 0.8, 1)
    var layer: Int = 0
    var lines = false
    var isSupport = false
    var filament: Int? = nil
    var vertexFilaments:[Int]=[]
    func isVisible(layer: Int, showSupports: Bool) -> Bool {self.layer <= layer && (showSupports || !isSupport)}
    var textureCoordinates: [SIMD2<Float>] = []
    var textureImage: CGImage? = nil
    var textureClamped = false
    var texturedGeometry: SCNGeometry? = nil
}
struct LoadedModel {
    let id=UUID()
    var name: String
    var format: String
    var parts: [MeshPart]
    var warnings: [String] = []
    var plates: [String] = []
    var filamentPalette:[Int:SIMD4<Float>]=[:]
    var triangleCount: Int { parts.filter { !$0.lines }.reduce(0) { $0 + $1.vertices.count / 3 } }
    var layers: Int { parts.map(\.layer).max() ?? 0 }
    var bounds: (SIMD3<Float>, SIMD3<Float>) {
        var lo = SIMD3<Float>(repeating: .greatestFiniteMagnitude), hi = -lo
        for part in parts { for v in part.vertices { lo = simd_min(lo, v); hi = simd_max(hi, v) } }
        return lo.x.isFinite && lo.x != .greatestFiniteMagnitude ? (lo, hi) : (.zero, SIMD3<Float>(repeating: 1))
    }
    var dimensions: String {
        let d = bounds.1 - bounds.0
        return String(format: "%.1f × %.1f × %.1f mm", d.x, d.y, d.z)
    }
}
func rgba(_ hex: String) -> SIMD4<Float> {
    let s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
    guard let v = UInt64(s, radix: 16), s.count == 6 || s.count == 8 else { return SIMD4(0.17,0.85,0.8,1) }
    if s.count == 8 { return SIMD4(Float((v >> 24) & 255)/255, Float((v >> 16) & 255)/255, Float((v >> 8) & 255)/255, Float(v & 255)/255) }
    return SIMD4(Float((v >> 16) & 255)/255, Float((v >> 8) & 255)/255, Float(v & 255)/255,1)
}

struct ModelLoader {
    static let maxVertices = 9_000_000
    static func load(url: URL, companions: [URL] = []) throws -> LoadedModel {
        let values = try url.resourceValues(forKeys: [.fileSizeKey])
        guard (values.fileSize ?? 0) <= 256 * 1024 * 1024 else { throw ViewerError.invalid("Die Datei ist zu groß. Bitte ein Modell unter 256 MB öffnen.") }
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        let namedExtension = url.pathExtension.lowercased()
        let ext = ImportFileName.modelExtensions.contains(namedExtension) ? namedExtension:(ImportFileName.inferredExtension(data) ?? namedExtension)
        var result: LoadedModel
        switch ext {
        case "stl": result = try stl(data)
        case "obj": result = try OBJReader.file(url,companions:companions)
        case "gcode", "gco", "g": result = try GCodeReader.read(String(decoding: data, as: UTF8.self))
        case "3mf", "zip":
            let archive = try ModelArchive(data: data)
            if ext == "zip", !archive.entries.keys.contains(where:{$0.lowercased()=="3d/3dmodel.model"}) {result=try OBJReader.archive(archive)}
            else {result=try ThreeMFReader.read(archive)}
        default: throw ViewerError.invalid("Bitte STL, OBJ, 3MF, G-Code oder ein OBJ-ZIP öffnen. MTL-Dateien zusammen mit dem OBJ auswählen.")
        }
        guard !result.parts.isEmpty, result.parts.contains(where: {!$0.vertices.isEmpty}) else { throw ViewerError.invalid("Die Datei enthält keine darstellbare Geometrie oder Druckpfade.") }
        result.name = url.deletingPathExtension().lastPathComponent
        return result
    }
    static func stl(_ data: Data) throws -> LoadedModel {
        var vertices: [SIMD3<Float>] = []
        if data.count >= 84, data.u32(80) <= maxVertices/3, 84 + data.u32(80) * 50 == data.count {
            vertices.reserveCapacity(data.u32(80)*3)
            for face in 0..<data.u32(80) {
                let base = 84 + face * 50 + 12
                for i in 0..<3 { let n = base + i*12; vertices.append(SIMD3(data.float(n), data.float(n+4), data.float(n+8))) }
            }
        } else {
            for line in String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline) {
                let p = line.split(whereSeparator: \.isWhitespace)
                if p.first == "vertex", p.count == 4, let x=Float(p[1]), let y=Float(p[2]), let z=Float(p[3]) { vertices.append(SIMD3(x,y,z)) }
                guard vertices.count <= maxVertices else { throw ViewerError.invalid("Das STL enthält zu viele Dreiecke.") }
            }
        }
        guard !vertices.isEmpty, vertices.count % 3 == 0, vertices.allSatisfy({$0.x.isFinite && $0.y.isFinite && $0.z.isFinite}) else { throw ViewerError.invalid("Das STL ist leer oder beschädigt.") }
        return LoadedModel(name: "", format: "STL", parts: [MeshPart(name: "Modell", vertices: vertices)])
    }
    static func parseMTL(_ text: String) -> [String: SIMD4<Float>] {
        var name = "", result: [String: SIMD4<Float>] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            let p=line.split(whereSeparator: \.isWhitespace)
            if p.first == "newmtl" { name=p.dropFirst().joined(separator: " ") }
            if p.first == "Kd", p.count >= 4, let r=Float(p[1]), let g=Float(p[2]), let b=Float(p[3]) { result[name]=SIMD4(r,g,b,1) }
        }
        return result
    }
    static func obj(_ text:String,materials:[String:SIMD4<Float>]) throws -> LoadedModel {
        try OBJReader.read(text,source:"model.obj",readAsset:{_ in nil},fallback:materials)
    }
}
