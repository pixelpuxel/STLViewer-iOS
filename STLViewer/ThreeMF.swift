import Foundation
import simd

final class XMLTree: NSObject, XMLParserDelegate {
    final class Element {
        let tag: String; let attributes:[String:String]; var children:[Element]=[]; var text=""; var mesh:Mesh?; var meshPointCount=0; var meshTriangleCount=0
        init(_ name:String,_ attributes:[String:String]) {tag=name.components(separatedBy:":").last!; self.attributes=attributes}
        func attr(_ key:String)->String? {attributes[key] ?? attributes.first(where:{$0.key.components(separatedBy:":").last == key})?.value}
        func child(_ tag:String)->Element? {children.first {$0.tag == tag}}
        func all(_ tag:String)->[Element] {children.filter {$0.tag == tag}}
    }
    final class Mesh {
        var points:[SIMD3<Float>]=[]
        var triangles:[SIMD3<Int32>]=[]
        var properties:[Int:[String:String]]=[:]
    }
    private var compactMeshes=false,suppressedLeaf=false,nodeCount=0
    private var currentMesh:Mesh?
    private var pointCount=0,triangleCount=0,geometryLimit=ModelLoader.maxVertices
    private var failure:Error?
    var root:Element?; var stack:[Element]=[]
    static func parse(_ data:Data) throws ->Element {try parse(XMLParser(data:data))}
    static func parse(_ stream:InputStream,maximumVertices:Int=ModelLoader.maxVertices) throws ->Element {try parse(XMLParser(stream:stream),compactMeshes:true,maximumVertices:maximumVertices)}
    private static func parse(_ parser:XMLParser,compactMeshes:Bool=false,maximumVertices:Int=ModelLoader.maxVertices) throws ->Element {
        let delegate=XMLTree();delegate.compactMeshes=compactMeshes;delegate.geometryLimit=max(0,min(maximumVertices,ModelLoader.maxVertices))
        parser.shouldResolveExternalEntities=false;parser.delegate=delegate
        let success=parser.parse()
        if let failure=delegate.failure {throw failure}
        guard success,let root=delegate.root else {throw ViewerError.invalid("Die 3MF-XML-Datei ist beschädigt.")}
        root.meshPointCount=delegate.pointCount;root.meshTriangleCount=delegate.triangleCount
        return root
    }
    func parser(_ parser:XMLParser,didStartElement name:String,namespaceURI:String?,qualifiedName:String?,attributes:[String:String]) {
        func reject(_ message:String) {failure=ViewerError.invalid(message);parser.abortParsing()}
        let tag=name.components(separatedBy:":").last ?? name
        if suppressedLeaf {reject("Ungültig verschachtelte 3MF-Geometrie.");return}
        if compactMeshes,let mesh=currentMesh {
            if tag=="vertex",stack.last?.tag=="vertices" {
                guard let x=Float(attributes["x"] ?? ""),let y=Float(attributes["y"] ?? ""),let z=Float(attributes["z"] ?? ""),x.isFinite,y.isFinite,z.isFinite else {reject("Ungültiger 3MF-Punkt.");return}
                guard pointCount<geometryLimit else {reject("Das 3MF enthält zu viele Punkte.");return}
                pointCount+=1;mesh.points.append(SIMD3(x,y,z));suppressedLeaf=true;return
            }
            if tag=="triangle",stack.last?.tag=="triangles" {
                guard let a=Int32(attributes["v1"] ?? ""),let b=Int32(attributes["v2"] ?? ""),let c=Int32(attributes["v3"] ?? ""),min(a,min(b,c))>=0 else {reject("Ungültiger 3MF-Dreiecksindex.");return}
                guard triangleCount<geometryLimit/3 else {reject("Das 3MF enthält mehr als drei Millionen Dreiecke.");return}
                var properties=attributes;for key in ["v1","v2","v3"] {properties.removeValue(forKey:key)}
                if !properties.isEmpty {mesh.properties[mesh.triangles.count]=properties}
                triangleCount+=1;mesh.triangles.append(SIMD3(a,b,c));suppressedLeaf=true;return
            }
        }
        nodeCount+=1
        guard nodeCount<=200_000 else {reject("Das 3MF enthält zu viele Metadaten oder Objekte.");return}
        let element=Element(name,attributes)
        if compactMeshes,tag=="mesh" {let mesh=Mesh();element.mesh=mesh;currentMesh=mesh}
        stack.last?.children.append(element);if root==nil {root=element};stack.append(element)
        if stack.count>64 {reject("Zu tief verschachtelte 3MF-XML-Datei.")}
    }
    func parser(_ parser:XMLParser,didEndElement name:String,namespaceURI:String?,qualifiedName:String?) {
        if suppressedLeaf {suppressedLeaf=false;return}
        if stack.last?.tag=="mesh" {currentMesh=nil}
        _=stack.popLast()
    }
    func parser(_ parser:XMLParser,foundCharacters string:String) {
        guard !suppressedLeaf,let element=stack.last else {return}
        if compactMeshes,["model","resources","object","mesh","vertices","triangles","build","components"].contains(element.tag) {return}
        if element.text.utf8.count+string.utf8.count>4*1024*1024 {failure=ViewerError.invalid("Ein 3MF-Metadatenfeld ist zu groß.");parser.abortParsing();return}
        element.text+=string
    }

}

enum ThreeMFReader {
    typealias Element=XMLTree.Element
    static func transform(_ text:String?) -> simd_float4x4 {
        guard let n=text?.split(whereSeparator: \.isWhitespace).compactMap({Float($0)}),n.count == 12,n.allSatisfy(\.isFinite) else {return matrix_identity_float4x4}
        return simd_float4x4(columns:(SIMD4(n[0],n[1],n[2],0),SIMD4(n[3],n[4],n[5],0),SIMD4(n[6],n[7],n[8],0),SIMD4(n[9],n[10],n[11],1)))
    }
    static func read(_ archive:ModelArchive) throws -> LoadedModel {
        let modelPaths=archive.entries.keys.filter {$0.lowercased().hasSuffix(".model")}.sorted()
        let gcodes=archive.entries.keys.filter {$0.lowercased().hasSuffix(".gcode")}.sorted()
        guard !modelPaths.isEmpty else {
            if let gcode=gcodes.first {var result=try GCodeReader.readArchive(archive,path:gcode);result.plates=gcodes;return result}
            throw ViewerError.invalid("Dieses 3MF enthält weder ein Modell noch G-Code.")
        }
        var documents:[String:Element]=[:],cachedPointCount=0,cachedTriangleCount=0
        func document(_ path:String) throws -> Element {
            let key=ModelArchive.clean(path)
            if let d=documents[key] {return d}
            let d=try archive.withReadStream(key) {try XMLTree.parse($0)}
            cachedPointCount+=d.meshPointCount;cachedTriangleCount+=d.meshTriangleCount
            guard cachedPointCount<=ModelLoader.maxVertices,cachedTriangleCount<=ModelLoader.maxVertices/3 else {throw ViewerError.invalid("Die benötigten 3MF-Modelldaten enthalten zu viel Geometrie für die Vorschau.")}
            documents[key]=d;return d
        }
        var rootPath=modelPaths.first(where:{$0.lowercased() == "3d/3dmodel.model"}) ?? modelPaths[0]
        if archive.entries["_rels/.rels"] != nil {
            let rels=try XMLTree.parse(archive.read("_rels/.rels"))
            if let model=rels.all("Relationship").first(where:{$0.attr("Type")?.hasSuffix("/3dmodel")==true}),let target=model.attr("Target") {
                guard model.attr("TargetMode") != "External" else {throw ViewerError.invalid("Externe 3MF-Modelldaten werden nicht aus dem Internet geladen.")}
                rootPath=ModelArchive.clean(target)
            }
        }
        let root=try document(rootPath)
        var palette=[rgba("35D9C5"),rgba("FF855E"),rgba("A798FF"),rgba("F8CF7D")], assignments:[String:Int]=[:]
        if archive.entries["Metadata/project_settings.config"] != nil,
           let json=try JSONSerialization.jsonObject(with:archive.read("Metadata/project_settings.config")) as? [String:Any],
           let colors=(json["filament_colour"] ?? json["filament_color"]) as? [String], !colors.isEmpty {palette=colors.map(rgba)}
        if archive.entries["Metadata/model_settings.config"] != nil {
            let settings=try XMLTree.parse(archive.read("Metadata/model_settings.config"))
            for object in settings.all("object") {
                let id=object.attr("id") ?? ""
                for meta in object.all("metadata") where meta.attr("key") == "extruder" {assignments[id]=Int(meta.attr("value") ?? "1")}
                for part in object.all("part") {for meta in part.all("metadata") where meta.attr("key") == "extruder" {assignments[id+":"+(part.attr("id") ?? "")]=Int(meta.attr("value") ?? "1")}}
            }
        }
        var parts:[MeshPart]=[], warnings=Set<String>(), vertexCount=0
        func resourceColors(_ doc:Element,_ pid:String?) -> [SIMD4<Float>] {
            guard let id=pid,let group=doc.child("resources")?.children.first(where:{$0.attr("id")==id}) else {return []}
            return group.children.compactMap {element in (element.attr("color") ?? element.attr("displaycolor")).map(rgba)}
        }
        func emit(path:String,id:String,matrix:simd_float4x4,inherited:Int,owner:String,depth:Int) throws {
            guard depth < 32 else {throw ViewerError.invalid("Zyklische oder zu tief verschachtelte 3MF-Komponenten.")}
            let doc=try document(path)
            guard let object=doc.child("resources")?.all("object").first(where:{$0.attr("id")==id}) else {throw ViewerError.invalid("Eine 3MF-Komponente fehlt (\(id)).")}
            let extruder=assignments[owner+":"+id] ?? assignments[id] ?? inherited
            let base=palette[max(0,extruder-1)%palette.count]
            if let mesh=object.child("mesh") {
                guard let compact=mesh.mesh else {throw ViewerError.invalid("Die 3MF-Geometrie fehlt.")}
                let points=compact.points.map {point ->SIMD3<Float> in
                    let p=matrix*SIMD4(point.x,point.y,point.z,1);return SIMD3(p.x,p.y,p.z)
                }
                var vertices:[SIMD3<Float>]=[],colors:[SIMD4<Float>]=[],vertexFilaments:[Int]=[]
                let objectColors=resourceColors(doc,object.attr("pid")), objectIndex=Int(object.attr("pindex") ?? "0") ?? 0
                let objectColor=objectColors.indices.contains(objectIndex) ? objectColors[objectIndex]:base
                let objectFilament=objectColors.indices.contains(objectIndex) ? -1:max(0,extruder-1)
                for (triangleIndex,indices) in compact.triangles.enumerated() {
                    let attributes=compact.properties[triangleIndex] ?? [:]
                    func attribute(_ key:String)->String? {attributes[key] ?? attributes.first(where:{$0.key.components(separatedBy:":").last==key})?.value}
                    if let paint=attribute("paint_color"),!paint.isEmpty {
                        let tri=try (1...3).map {i -> SIMD3<Float> in
                            let index=Int(indices[i-1]);guard points.indices.contains(index) else {throw ViewerError.invalid("Ungültiger 3MF-Dreiecksindex.")};return points[index]
                        }
                        for face in try PaintSelector.decode(paint,triangle:tri) {
                            vertices.append(contentsOf:face.points)
                            let color=face.state==0 ? objectColor:palette.indices.contains(face.state-1) ? palette[face.state-1]:objectColor
                            colors.append(contentsOf:[color,color,color])
                            let filament=face.state>0 && palette.indices.contains(face.state-1) ? face.state-1:objectFilament
                            vertexFilaments.append(contentsOf:[filament,filament,filament]);vertexCount += 3
                            guard vertexCount<=ModelLoader.maxVertices else {throw ViewerError.invalid("Das bemalte 3MF enthält zu viele Flächen.")}
                        }
                        continue
                    }
                    let tc=resourceColors(doc,attribute("pid") ?? object.attr("pid"))
                    for i in 1...3 {
                        let index=Int(indices[i-1]);guard points.indices.contains(index) else {throw ViewerError.invalid("Ungültiger 3MF-Dreiecksindex.")}
                        vertices.append(points[index]);let colorIndex=Int(attribute("p\(i)") ?? attribute("p1") ?? object.attr("pindex") ?? "0") ?? 0
                        colors.append(tc.indices.contains(colorIndex) ? tc[colorIndex]:objectColor)
                        vertexFilaments.append(tc.indices.contains(colorIndex) ? -1:objectFilament)
                    }
                    vertexCount += 3
                    guard vertexCount <= ModelLoader.maxVertices else {throw ViewerError.invalid("Das 3MF enthält mehr als drei Millionen Dreiecke.")}
                }
                if !vertices.isEmpty {parts.append(MeshPart(name:object.attr("name") ?? "Objekt \(id)",vertices:vertices,colors:colors,color:base,filament:max(0,extruder-1),vertexFilaments:vertexFilaments))}
            }
            for component in object.child("components")?.all("component") ?? [] {
                let nextPath=component.attr("path").map {ModelArchive.clean($0.hasPrefix("/") ? $0:(path as NSString).deletingLastPathComponent+"/"+$0)} ?? path
                try emit(path:nextPath,id:component.attr("objectid") ?? "",matrix:matrix*transform(component.attr("transform")),inherited:extruder,owner:owner,depth:depth+1)
            }
        }
        let unit=root.attr("unit") ?? "millimeter"
        let factor:Float=["micron":0.001,"millimeter":1,"centimeter":10,"inch":25.4,"foot":304.8,"meter":1000][unit] ?? 1
        let scale=simd_float4x4(diagonal:SIMD4(factor,factor,factor,1))
        for item in root.child("build")?.all("item") ?? [] where item.attr("printable") != "0" {
            let id=item.attr("objectid") ?? ""
            try emit(path:rootPath,id:id,matrix:scale*transform(item.attr("transform")),inherited:assignments[id] ?? 1,owner:id,depth:0)
        }
        for resource in root.child("resources")?.children ?? [] where ["texture2d","texture2dgroup","multiproperties"].contains(resource.tag) {warnings.insert("3MF-Bildtexturen und kombinierte Materialeigenschaften werden mit Ersatzfarbe angezeigt.")}
        if parts.isEmpty,let path=gcodes.first {
            var toolpath=try GCodeReader.readArchive(archive,path:path);toolpath.plates=gcodes;return toolpath
        }
        return LoadedModel(name:"",format:"3MF",parts:parts,warnings:warnings.sorted(),plates:gcodes,filamentPalette:Dictionary(uniqueKeysWithValues:Set(parts.flatMap(\.vertexFilaments)).filter {palette.indices.contains($0)}.map {($0,palette[$0])}))
    }
}
