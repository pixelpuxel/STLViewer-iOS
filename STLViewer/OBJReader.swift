import Foundation
import ImageIO
import simd

/// OBJ and MTL share a virtual asset namespace. ZIP assets never need extraction.
enum OBJReader {
    struct Material {
        var color = SIMD4<Float>(1,1,1,1)
        var image: CGImage?
        var scale = SIMD2<Float>(repeating:1)
        var offset = SIMD2<Float>.zero
        var clamped = false
    }
    typealias ReadAsset = (String) throws -> Data?

    static func tokens(_ text:String) -> [String] {
        var result:[String]=[],word="",quote:Character?
        for c in text {
            if c == "\"" || c == "'" {
                if quote == c {quote=nil} else if quote == nil {quote=c} else {word.append(c)}
            } else if c == "#" && quote == nil {break}
            else if c.isWhitespace && quote == nil {if !word.isEmpty {result.append(word);word=""}}
            else {word.append(c)}
        }
        if !word.isEmpty {result.append(word)}
        return result
    }
    static func path(_ reference:String, relativeTo source:String) -> String? {
        let reference=reference.replacingOccurrences(of:"\\",with:"/")
        guard !reference.hasPrefix("/"), !reference.contains(":"), !reference.contains("\0") else {return nil}
        var parts=source.split(separator:"/").dropLast().map(String.init)
        for component in reference.split(separator:"/") {
            if component == "." {continue}
            if component == ".." {guard !parts.isEmpty else {return nil};parts.removeLast()}
            else {parts.append(String(component))}
        }
        return parts.joined(separator:"/")
    }
    static func read(_ text:String, source:String, readAsset:ReadAsset, fallback:[String:SIMD4<Float>]=[:]) throws -> LoadedModel {
        var materials=fallback.mapValues {value -> Material in var m=Material();m.color=value;return m}
        var warnings=Set<String>(),libraries:[String]=[]
        let lines=text.replacingOccurrences(of:"\\\r\n",with:"").replacingOccurrences(of:"\\\n",with:"").split(whereSeparator:\.isNewline)
        var loadedLibraries=Set<String>(),images:[String:CGImage]=[:],decodedPixels=0
        for line in lines {
            let p=tokens(String(line));guard p.first == "mtllib" else {continue}
            let joined=p.dropFirst().joined(separator:" ")
            if let key=path(joined,relativeTo:source), let _=try readAsset(key) {libraries.append(key)}
            else {libraries += p.dropFirst().compactMap {path($0,relativeTo:source)}}
        }
        for library in libraries where loadedLibraries.insert(library).inserted {
            guard let data=try readAsset(library) else {warnings.insert("OBJ: MTL-Datei fehlt. Bitte das vollständige ZIP oder alle Begleitdateien öffnen.");continue}
            var name=""
            for line in String(decoding:data,as:UTF8.self).split(whereSeparator:\.isNewline) {
                let p=tokens(String(line));guard let command=p.first else {continue}
                if command == "newmtl" {name=p.dropFirst().joined(separator:" ");materials[name]=Material()}
                guard !name.isEmpty else {continue}
                if command == "Kd", p.count>=4, let r=Float(p[1]),let g=Float(p[2]),let b=Float(p[3]),[r,g,b].allSatisfy(\.isFinite) {let alpha=materials[name]?.color.w ?? 1;materials[name]?.color=SIMD4(r,g,b,alpha)}
                if ["d","Tr"].contains(command),let raw=p.last,let value=Float(raw),value.isFinite {
                    materials[name]?.color.w=min(1,max(0,command == "Tr" ? 1-value:value))
                }
                if command == "map_Kd" {
                    var index=1,scale=SIMD2<Float>(repeating:1),offset=SIMD2<Float>.zero,clamped=false,unsupported=false
                    while index<p.count && p[index].hasPrefix("-") {
                        let option=p[index];index+=1
                        if option == "-s" || option == "-o" || option == "-t" {
                            var values:[Float]=[]
                            while index<p.count,values.count<3,let value=Float(p[index]),value.isFinite {values.append(value);index+=1}
                            if option == "-s",let first=values.first {scale=SIMD2(first,values.count>1 ? values[1]:first)}
                            if option == "-o",let first=values.first {offset=SIMD2(first,values.count>1 ? values[1]:0)}
                        } else if ["-clamp","-blendu","-blendv","-cc","-imfchan","-type","-texres","-bm","-boost"].contains(option) {
                            if index<p.count {if option == "-clamp" {clamped=p[index].lowercased()=="on"};index+=1}
                        } else if option == "-mm" {index=min(index+2,p.count)}
                        else {unsupported=true;break}
                    }
                    guard !unsupported,index<p.count,let key=path(p[index...].joined(separator:" "),relativeTo:library) else {warnings.insert("OBJ: Eine Texturreferenz ist ungültig oder nicht unterstützt.");continue}
                    var image=images[key]
                    if image == nil,let bytes=try readAsset(key),bytes.count<=64*1024*1024,let source=CGImageSourceCreateWithData(bytes as CFData,nil) {
                        // Bound decoded memory, including huge compressed images.
                        if let decoded=CGImageSourceCreateThumbnailAtIndex(source,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceThumbnailMaxPixelSize:4096,kCGImageSourceCreateThumbnailWithTransform:true] as CFDictionary) {
                            let pixels=decoded.width*decoded.height
                            if decodedPixels+pixels<=32*1024*1024 {decodedPixels+=pixels;image=decoded;images[key]=decoded}
                        }
                    }
                    if let image {materials[name]?.image=image;materials[name]?.scale=scale;materials[name]?.offset=offset;materials[name]?.clamped=clamped}
                    else {warnings.insert("OBJ: Bildtextur fehlt, ist beschädigt oder zu groß: \((key as NSString).lastPathComponent)")}
                }
            }
        }
        var points:[SIMD3<Float>]=[],vertexColors:[SIMD4<Float>]=[],uvs:[SIMD2<Float>]=[],parts:[MeshPart]=[]
        var part=MeshPart(name:"Modell",vertices:[]),count=0
        func flush() {
            if !part.vertices.isEmpty {parts.append(part)}
            let name=part.name,color=part.color,image=part.textureImage,clamped=part.textureClamped
            part=MeshPart(name:name,vertices:[],color:color,textureImage:image,textureClamped:clamped)
        }
        func index(_ value:String,_ count:Int) throws -> Int {
            guard let number=Int(value),number != 0 else {throw ViewerError.invalid("Ungültiger OBJ-Flächenindex.")}
            let index=number<0 ? count+number:number-1
            guard index>=0,index<count else {throw ViewerError.invalid("OBJ-Flächenindex außerhalb des Modells.")}
            return index
        }
        var material=Material();material.color=rgba("2BD9C5")
        for line in lines {
            let p=tokens(String(line));guard let command=p.first else {continue}
            switch command {
            case "v":
                let v=p.dropFirst().compactMap(Float.init)
                guard v.count>=3,v.allSatisfy(\.isFinite) else {throw ViewerError.invalid("Ungültiger OBJ-Punkt.")}
                points.append(SIMD3(v[0],v[1],v[2]));vertexColors.append(v.count>=6 ? SIMD4(v[3],v[4],v[5],1):SIMD4(repeating:-1))
            case "vt":
                guard p.count>=3,let u=Float(p[1]),let v=Float(p[2]),u.isFinite,v.isFinite else {throw ViewerError.invalid("Ungültige OBJ-Texturkoordinate.")}
                uvs.append(SIMD2(u,v))
            case "o","g":flush();part.name=p.dropFirst().joined(separator:" ")
            case "usemtl":
                flush();material=materials[p.dropFirst().joined(separator:" ")] ?? Material()
                part.color=material.color;part.textureImage=material.image;part.textureClamped=material.clamped
            case "f":
                let indices=try p.dropFirst().map {token -> (Int,Int?) in
                    let fields=token.split(separator:"/",omittingEmptySubsequences:false).map(String.init)
                    return (try index(fields[0],points.count),fields.count>1 && !fields[1].isEmpty ? try index(fields[1],uvs.count):nil)
                }
                if indices.count>=3 {
                    guard count+(indices.count-2)*3<=ModelLoader.maxVertices else {throw ViewerError.invalid("Das OBJ ist zu groß.")}
                    for i in 1..<(indices.count-1) {for (vertex,uv) in [indices[0],indices[i],indices[i+1]] {
                        part.vertices.append(points[vertex]);count+=1
                        part.colors.append(vertexColors[vertex].x>=0 ? vertexColors[vertex]:(part.textureImage == nil ? part.color:SIMD4(repeating:1)))
                        if let uv {part.textureCoordinates.append(uvs[uv]*material.scale+material.offset)}
                        else {part.textureCoordinates.append(.zero);if part.textureImage != nil {warnings.insert("OBJ: Für einzelne Flächen fehlen Texturkoordinaten.")}}
                    }}
                }
            default:break
            }
            guard points.count<=ModelLoader.maxVertices,uvs.count<=ModelLoader.maxVertices else {throw ViewerError.invalid("Das OBJ ist zu groß.")}
        }
        flush()
        return LoadedModel(name:"",format:"OBJ",parts:parts,warnings:warnings.sorted())
    }
    static func archive(_ archive:ModelArchive) throws -> LoadedModel {
        let objects=archive.entries.keys.filter {!$0.hasPrefix("__MACOSX/") && !$0.split(separator:"/").contains(where:{$0.hasPrefix(".")}) && $0.lowercased().hasSuffix(".obj")}.sorted()
        guard let object=objects.first else {throw ViewerError.invalid("Das ZIP enthält keine OBJ-Datei. Bitte OBJ, MTL und Bilder gemeinsam als ZIP öffnen.")}
        func resolve(_ key:String)->String? {
            if archive.entries[key] != nil {return key}
            let matches=archive.entries.keys.filter {$0.caseInsensitiveCompare(key) == .orderedSame}
            return matches.count==1 ? matches.first:nil
        }
        var model=try read(String(decoding:archive.read(object),as:UTF8.self),source:object,readAsset:{key in guard let key=resolve(key) else {return nil};return try archive.read(key)})
        if objects.count>1 {model.warnings.append("ZIP enthält mehrere OBJ-Dateien. Angezeigt wird \((object as NSString).lastPathComponent).")}
        return model
    }
    static func file(_ url:URL,companions:[URL]) throws -> LoadedModel {
        let root=url.deletingLastPathComponent().standardizedFileURL
        let assets=[url]+companions
        return try read(String(contentsOf:url,encoding:.utf8),source:url.lastPathComponent,readAsset:{key in
            let exact=root.appendingPathComponent(key).standardizedFileURL
            guard exact.path.hasPrefix(root.path+"/") else {return nil}
            let matching=assets.filter {$0.lastPathComponent.caseInsensitiveCompare((key as NSString).lastPathComponent) == .orderedSame}
            let file=assets.first(where:{$0.standardizedFileURL==exact}) ?? (matching.count==1 ? matching.first:nil) ?? exact
            guard FileManager.default.fileExists(atPath:file.path) else {return nil}
            return try Data(contentsOf:file,options:.mappedIfSafe)
        })
    }
}
