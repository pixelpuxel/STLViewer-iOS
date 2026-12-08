import Foundation
import simd

enum GCodeReader {
    static func readArchive(_ archive:ModelArchive,path:String) throws -> LoadedModel {
        var palette:[SIMD4<Float>]?
        if let key=archive.entries.keys.first(where:{$0.lowercased()=="metadata/project_settings.config"}),
           let bytes=try? archive.read(key),let settings=(try? JSONSerialization.jsonObject(with:bytes)) as? [String:Any],
           let colors=(settings["filament_colour"] ?? settings["filament_color"]) as? [String] {palette=colors.map(rgba)}
        return try read(String(decoding:archive.read(path),as:UTF8.self),filamentColors:palette)
    }
    static func tokenize(_ line:Substring) throws -> (String,[Character:Float]) {
        let bytes=Array(line.utf8);var index=0,command="",values:[Character:Float]=[:]
        while index<bytes.count {
            var letter=bytes[index];index += 1
            if letter==59 || letter==42 {break}
            if letter==40 {while index<bytes.count && bytes[index] != 41 {index += 1};continue}
            if letter>=97 && letter<=122 {letter -= 32}
            guard letter>=65 && letter<=90 else {continue}
            while index<bytes.count && (bytes[index]==32 || bytes[index]==9) {index += 1}
            var sign:Float=1,value:Float=0,fraction:Float=0.1,decimal=false,found=false
            if index<bytes.count && (bytes[index]==43 || bytes[index]==45) {if bytes[index]==45 {sign = -1};index += 1}
            while index<bytes.count {
                let digit=bytes[index]
                if digit==46 && !decimal {decimal=true;index += 1;continue}
                guard digit>=48 && digit<=57 else {break}
                found=true
                if decimal {value += Float(digit-48)*fraction;fraction *= 0.1} else {value=value*10+Float(digit-48)}
                index += 1
            }
            guard found else {continue}
            value *= sign
            guard value.isFinite else {throw ViewerError.invalid("Ungültiger Zahlenwert im G-Code.")}
            if letter==71 || letter==77 || letter==84 {
                if command.isEmpty && abs(value)<1_000_000 {command="\(Character(UnicodeScalar(letter)))\(Int(value))"}
            } else {values[Character(UnicodeScalar(letter))]=value}
        }
        return (command,values)
    }
    static func read(_ text: String,filamentColors:[SIMD4<Float>]?=nil) throws -> LoadedModel {
        var position=SIMD3<Float>.zero, extrusion: Float=0, absolute=true, absoluteE=true, scale:Float=1
        var tool=0, layer=0, lastZ:Float = -.greatestFiniteMagnitude, plane="G17"
        var palette=filamentColors.flatMap {$0.isEmpty ? nil:$0} ?? [rgba("35D9C5"),rgba("FF855E"),rgba("A798FF"),rgba("F8CF7D")]
        // Bambu/Prusa put the effective filament palette in the footer too.
        // Read it before building any paths, not after their colours were set.
        for raw in text.split(whereSeparator: \.isNewline) where raw.trimmingCharacters(in:.whitespaces).hasPrefix(";") {
            if raw.contains("filament_colour") || raw.contains("filament_color") {
                let tokens=raw.components(separatedBy:CharacterSet(charactersIn:";=, \"[]")).filter {$0.hasPrefix("#") && ($0.count==7 || $0.count==9)}
                if !tokens.isEmpty {palette=tokens.map(rgba)}
            }
        }
        var parts:[MeshPart]=[], current=MeshPart(name:"Druckpfad",vertices:[], lines:true), segments=0
        var arcWarning=false
        func flush() { if !current.vertices.isEmpty { parts.append(current); current.vertices=[] } }
        for raw in text.split(whereSeparator: \.isNewline) {
            let line=raw.trimmingCharacters(in:.whitespaces)
            if line.first == ";" {
                let comment=line.dropFirst().trimmingCharacters(in:.whitespaces)
                let marker=comment.lowercased()
                if marker.hasPrefix("feature:") || marker.hasPrefix("type:") {
                    let role=marker.split(separator:":",maxSplits:1).last?.trimmingCharacters(in:.whitespaces) ?? ""
                    let support=role.hasPrefix("support")
                    if support != current.isSupport {flush();current.isSupport=support}
                }
                continue
            }
            let (command,values)=try tokenize(raw)
            switch command {
            case "G90":absolute=true
            case "G91":absolute=false
            case "M82":absoluteE=true
            case "M83":absoluteE=false
            case "G20":scale=25.4
            case "G21":scale=1
            case "G17", "G18", "G19":plane=command
            case "G92":
                for (i,key) in Array("XYZ").enumerated() {if let v=values[key] {position[i]=v*scale}}
                if let e=values["E"] {extrusion=e*scale}
            case "G0","G1","G2","G3":
                var next=position
                for (i,key) in Array("XYZ").enumerated() {if let v=values[key] {next[i]=(absolute ? 0:position[i])+v*scale}}
                let e=values["E"].map { $0*scale+(absoluteE ? 0:extrusion) } ?? extrusion
                guard next.x.isFinite,next.y.isFinite,next.z.isFinite,e.isFinite,simd_reduce_max(abs(next))<10_000_000 else {throw ViewerError.invalid("Ungültige G-Code-Koordinaten.")}
                if e-extrusion > 0.00001 && (simd_distance(position,next)>0.00001 || command == "G2" || command == "G3") {
                    if abs(next.z-lastZ)>0.0001 { flush(); layer += 1;lastZ=next.z }
                    current.layer=layer; current.filament=tool; current.color=palette[max(0,tool)%palette.count];current.name="Schicht \(layer) · Filament \(tool+1)"
                    if command == "G2" || command == "G3" {
                        if plane != "G17" {throw ViewerError.invalid("G-Code-Bögen außerhalb der XY-Ebene werden noch nicht unterstützt.")}
                        var center=SIMD2(position.x+(values["I"] ?? 0)*scale,position.y+(values["J"] ?? 0)*scale)
                        let a=SIMD2(position.x,position.y),b=SIMD2(next.x,next.y)
                        if let radius=values["R"], values["I"] == nil, values["J"] == nil {
                            let delta=b-a,d=simd_length(delta),r=abs(radius*scale)
                            if d>0,r>=d/2 {
                                let side:Float=(command == "G2" ? -1:1)*(radius<0 ? -1:1)
                                center=(a+b)/2+SIMD2(-delta.y,delta.x)/d*sqrt(max(0,r*r-d*d/4))*side
                            } else {throw ViewerError.invalid("Ungültiger G-Code-Kreisbogen.")}
                        }
                        let r=simd_distance(a,center),start=atan2(a.y-center.y,a.x-center.x)
                        var angle=atan2(b.y-center.y,b.x-center.x)-start
                        if command == "G2" {if angle>=0 {angle -= 2 * .pi}} else {if angle<=0 {angle += 2 * .pi}}
                        guard r>0,r.isFinite else {throw ViewerError.invalid("Ungültiger G-Code-Kreisbogen.")}
                        let steps=Int(min(2048,max(2,abs(angle)*r/0.3)))
                        var prev=position
                        for i in 1...steps {let t=Float(i)/Float(steps);let theta=start+angle*t;let p=i==steps ? next:SIMD3(center.x+cos(theta)*r,center.y+sin(theta)*r,position.z+(next.z-position.z)*t);current.vertices.append(contentsOf:[prev,p]);prev=p;segments += 1}
                    } else {current.vertices.append(contentsOf:[position,next]);segments += 1}
                }
                position=next;extrusion=e
            default:
                if command.first == "T",let n=Int(command.dropFirst()),n>=0,n<256 {flush();tool=n}
                if command == "G5" {arcWarning=true}
            }
            guard segments<=3_000_000 else {throw ViewerError.invalid("Der G-Code enthält mehr als drei Millionen Drucksegmente.")}
        }
        flush()
        return LoadedModel(name:"",format:"G-CODE",parts:parts,warnings:arcWarning ? ["G5-Splines sind in der Vorschau nicht enthalten."]:[],filamentPalette:Dictionary(uniqueKeysWithValues:Set(parts.compactMap(\.filament)).map {($0,palette[$0%palette.count])}))
    }
}

/// Export original machine instructions, never reconstruct them from preview geometry.
struct GCodeExport {
    let data: Data
    let filename: String
    static func read(source: URL, plate: String? = nil) throws -> GCodeExport {
        let data=try Data(contentsOf:source,options:.mappedIfSafe)
        guard data.count <= 256*1024*1024 else {throw ViewerError.invalid("Die Datei ist zu groß für den G-Code-Export.")}
        if let plate {
            let archive=try ModelArchive(data:data)
            guard plate.lowercased().hasSuffix(".gcode"),archive.entries[plate] != nil else {throw ViewerError.invalid("Diese Druckplatte enthält keinen G-Code.")}
            return GCodeExport(data:try archive.read(plate),filename:(plate as NSString).lastPathComponent)
        }
        guard ["gcode","gco","g"].contains(source.pathExtension.lowercased()) else {
            throw ViewerError.invalid("Bitte zuerst eine geslicte Druckplatte auswählen. Ein ungeslictes Modell enthält noch keinen G-Code.")
        }
        return GCodeExport(data:data,filename:source.deletingPathExtension().lastPathComponent+".gcode")
    }
}
