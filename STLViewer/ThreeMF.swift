import Foundation
import simd

final class XMLTree: NSObject, XMLParserDelegate {
    final class Element {
        let tag: String; let attributes:[String:String]; var children:[Element]=[]; var text=""
        init(_ name:String,_ attributes:[String:String]) {tag=name.components(separatedBy:":").last!; self.attributes=attributes}
        func attr(_ key:String)->String? {attributes[key] ?? attributes.first(where:{$0.key.components(separatedBy:":").last == key})?.value}
        func child(_ tag:String)->Element? {children.first {$0.tag == tag}}
        func all(_ tag:String)->[Element] {children.filter {$0.tag == tag}}
    }
    var root:Element?; var stack:[Element]=[]
    static func parse(_ data:Data) throws -> Element {
        let delegate=XMLTree(),parser=XMLParser(data:data);parser.shouldResolveExternalEntities=false;parser.delegate=delegate
        guard parser.parse(),let root=delegate.root else {throw ViewerError.invalid("Die 3MF-XML-Datei ist beschädigt.")};return root
    }
    func parser(_ parser:XMLParser,didStartElement name:String,namespaceURI:String?,qualifiedName:String?,attributes:[String:String]) {let e=Element(name,attributes);stack.last?.children.append(e);if root == nil {root=e};stack.append(e);if stack.count>64 {parser.abortParsing()}}
    func parser(_ parser:XMLParser,didEndElement:String,namespaceURI:String?,qualifiedName:String?) {_ = stack.popLast()}
    func parser(_ parser:XMLParser,foundCharacters string:String) {stack.last?.text += string}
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
        var documents:[String:Element]=[:]
        func document(_ path:String) throws -> Element {
            let key=ModelArchive.clean(path)
            if let d=documents[key] {return d}
            let d=try XMLTree.parse(archive.read(key));documents[key]=d;return d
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
                let points=try (mesh.child("vertices")?.all("vertex") ?? []).map { e -> SIMD3<Float> in
                    guard let x=Float(e.attr("x") ?? ""),let y=Float(e.attr("y") ?? ""),let z=Float(e.attr("z") ?? ""),x.isFinite,y.isFinite,z.isFinite else {throw ViewerError.invalid("Ungültiger 3MF-Punkt.")}
                    let p=matrix*SIMD4(x,y,z,1);return SIMD3(p.x,p.y,p.z)
                }
                var vertices:[SIMD3<Float>]=[],colors:[SIMD4<Float>]=[],vertexFilaments:[Int]=[]
                let objectColors=resourceColors(doc,object.attr("pid")), objectIndex=Int(object.attr("pindex") ?? "0") ?? 0
                let objectColor=objectColors.indices.contains(objectIndex) ? objectColors[objectIndex]:base
                let objectFilament=objectColors.indices.contains(objectIndex) ? -1:max(0,extruder-1)
                for triangle in mesh.child("triangles")?.all("triangle") ?? [] {
                    if let paint=triangle.attr("paint_color"),!paint.isEmpty {
                        let tri=try (1...3).map {i -> SIMD3<Float> in
                            guard let index=Int(triangle.attr("v\(i)") ?? ""),points.indices.contains(index) else {throw ViewerError.invalid("Ungültiger 3MF-Dreiecksindex.")};return points[index]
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
                    let tc=resourceColors(doc,triangle.attr("pid") ?? object.attr("pid"))
                    for i in 1...3 {
                        guard let index=Int(triangle.attr("v\(i)") ?? ""),points.indices.contains(index) else {throw ViewerError.invalid("Ungültiger 3MF-Dreiecksindex.")}
                        vertices.append(points[index]);let colorIndex=Int(triangle.attr("p\(i)") ?? triangle.attr("p1") ?? object.attr("pindex") ?? "0") ?? 0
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
