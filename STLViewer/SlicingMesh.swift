import Foundation

/// Use the same triangulated geometry as the viewer, without changing axes,
/// scale, part positions or the original OBJ/MTL/texture files.
enum SlicingMesh {
    static func prepare(_ source:URL,in directory:URL) throws ->URL {
        if source.pathExtension.lowercased()=="3mf" {return source}
        let model=try ModelLoader.load(url:source)
        if model.format=="3MF" {
            let target=directory.appendingPathComponent("Projekt.3mf")
            try FileManager.default.copyItem(at:source,to:target);return target
        }
        guard ["STL","OBJ"].contains(model.format),model.triangleCount>0,model.triangleCount<=1_000_000 else {
            throw ViewerError.invalid("Bitte STL, OBJ oder 3MF mit höchstens einer Million Dreiecken zum Slicen öffnen.")
        }
        var data=Data(repeating:0,count:80)
        func append(_ value:UInt32) {var value=value.littleEndian;withUnsafeBytes(of:&value) {data.append(contentsOf:$0)}}
        data.reserveCapacity(84+model.triangleCount*50);append(UInt32(model.triangleCount))
        for part in model.parts where !part.lines {
            for index in stride(from:0,to:part.vertices.count,by:3) {
                append(0);append(0);append(0)
                for vertex in part.vertices[index..<index+3] {append(vertex.x.bitPattern);append(vertex.y.bitPattern);append(vertex.z.bitPattern)}
                data.append(contentsOf:[0,0])
            }
        }
        let target=directory.appendingPathComponent("Modell.stl")
        try data.write(to:target,options:.atomic);return target
    }
}

