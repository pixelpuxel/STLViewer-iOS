import Foundation
import CryptoKit

/// Selected-plate derivatives, equivalent to Studio's SkipModel/WithSliceInfo.
/// Source ZIP, geometry, other plates, executable bytes and channel ids stay intact.
enum BambuTransportBuilder {
    struct Output {let gcode:URL,package:URL,configuration:URL;let plate:Int}
    static func prepare(source:URL,plate:Int,directory:URL) throws ->Output {
        guard (1...1000).contains(plate),source.isFileURL,source.deletingLastPathComponent().standardizedFileURL != directory.standardizedFileURL,
              (try source.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? Int.max)<=256*1024*1024 else {throw ViewerError.invalid("Bitte eine lokale geslicte 3MF-Datei unter 256 MB auswählen.")}
        let archive=try ModelArchive(data:Data(contentsOf:source))
        func read(_ name:String) throws ->Data {
            guard let entry=archive.entries[name],entry.size<=4*1024*1024 else {throw ViewerError.invalid("Die Bambu-Druckmetadaten fehlen oder sind zu groß.")};return try archive.read(name)
        }
        func xml(_ name:String) throws ->XMLTree.Element {
            let data=try read(name)
            guard !data.contains(0),String(decoding:data,as:UTF8.self).range(of:"<!") == nil else {throw ViewerError.invalid("Nicht unterstützte XML-Deklaration in der Druckdatei.")}
            return try XMLTree.parse(data)
        }
        func selected(_ root:XMLTree.Element,key:String) throws ->XMLTree.Element {
            let matches=root.all("plate").filter {$0.all("metadata").contains {$0.attr("key")==key && $0.attr("value")==String(plate)}}
            guard matches.count==1 else {throw ViewerError.invalid("Die Druckplatte ist nicht eindeutig ihren Metadaten zugeordnet.")};return matches[0]
        }
        let codePath="Metadata/plate_\(plate).gcode",model=try xml("Metadata/model_settings.config"),originalPlate=try selected(model,key:"plater_id")
        let references=originalPlate.all("metadata").filter {$0.attr("key")=="gcode_file"}.compactMap {$0.attr("value")}
        guard references==[codePath],let codeEntry=archive.entries[codePath],codeEntry.size>0,codeEntry.size<=240*1024*1024 else {throw ViewerError.invalid("Diese Druckplatte enthält kein eindeutig zugeordnetes Bambu-G-Code-Paket.")}
        let configPlate=XMLTree.Element("plate",originalPlate.attributes)
        configPlate.children=originalPlate.all("metadata").filter {$0.attr("key") != "gcode_file"}
        let configModel=XMLTree.Element(model.tag,model.attributes);configModel.children=[configPlate]
        let slices=try xml("Metadata/slice_info.config"),selectedSlice=try selected(slices,key:"index")
        slices.children=slices.children.filter {$0.tag != "plate" || $0 === selectedSlice}
        var entries:[String:Data]=["Metadata/project_settings.config":try read("Metadata/project_settings.config")]
        configPlate.children=try configPlate.children.filter {entry in
            guard (entry.attr("key") ?? "").hasSuffix("_file") else {return true}
            let name=entry.attr("value") ?? ""
            guard name.hasPrefix("Metadata/"),!name.contains(".."),["png","json"].contains((name as NSString).pathExtension.lowercased()) else {throw ViewerError.invalid("Eine Vorschau-Referenz der Druckplatte ist ungültig.")}
            guard archive.entries[name] != nil else {return false};entries[name]=try read(name);return true
        }
        entries["Metadata/model_settings.config"]=document(configModel)
        entries["Metadata/slice_info.config"]=document(slices)
        let original=try xml("3D/3dmodel.model"),core="http://schemas.microsoft.com/3dmanufacturing/core/2015/02"
        guard original.tag=="model",original.attributes.values.contains(core) else {throw ViewerError.invalid("Die 3MF-Hauptdatei hat keinen unterstützten Namensraum.")}
        var attributes=original.attributes.filter {$0.key=="unit" || $0.key=="xml:lang"};attributes["xmlns"]=core
        let minimal=XMLTree.Element("model",attributes);minimal.children=original.all("metadata")+[XMLTree.Element("resources",[:]),XMLTree.Element("build",[:])]
        entries["3D/3dmodel.model"]=document(minimal)
        for name in archive.entries.keys where name.range(of:#"^Metadata/filament_settings_[1-9][0-9]*\.config$"#,options:.regularExpression) != nil {entries[name]=try read(name)}
        entries["_rels/.rels"]=Data(#"<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rel0" Target="/3D/3dmodel.model" Type="http://schemas.microsoft.com/3dmanufacturing/2013/01/3dmodel"/></Relationships>"#.utf8)
        let types="<Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\"><Default Extension=\"model\" ContentType=\"application/vnd.ms-package.3dmanufacturing-3dmodel+xml\"/><Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/><Default Extension=\"config\" ContentType=\"text/xml\"/><Default Extension=\"png\" ContentType=\"image/png\"/><Default Extension=\"json\" ContentType=\"application/json\"/>"
        entries["[Content_Types].xml"]=Data((types+"</Types>").utf8)
        guard entries.values.reduce(0,{$0+$1.count})<=16*1024*1024 else {throw ViewerError.invalid("Die separate Druckkonfiguration ist zu groß.")}
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        try LocalStorageBudget.check(at:directory,bytes:Int64(codeEntry.size)*2+64*1024*1024)
        var base=""
        for character in source.deletingPathExtension().lastPathComponent {if base.utf8.count+String(character).utf8.count>150 {break};base.append(character)}
        if base.isEmpty {base="Druckplatte"}
        let codeURL=directory.appendingPathComponent(base+"-Platte-\(plate).gcode"),packageURL=directory.appendingPathComponent(base+"-Druckpaket.3mf"),configurationURL=directory.appendingPathComponent(".transport/Transportkonfiguration.3mf")
        guard [codeURL,packageURL,configurationURL].allSatisfy({!FileManager.default.fileExists(atPath:$0.path) && $0.standardizedFileURL != source.standardizedFileURL}) else {throw ViewerError.invalid("Das Ziel der Druckaufbereitung muss neu sein.")}
        try FileManager.default.createDirectory(at:configurationURL.deletingLastPathComponent(),withIntermediateDirectories:true)
        try ZIPWriter.write(entries,to:configurationURL)
        let instructions=try archive.read(codePath),digest=BambuPrintPackage.digest(instructions)
        try instructions.write(to:codeURL,options:.atomic)
        let checksum=Data(Insecure.MD5.hash(data:instructions).map {String(format:"%02x",$0)}.joined().utf8)
        if let md5=archive.entries[codePath+".md5"] {
            guard md5.size<=128,String(decoding:try archive.read(codePath+".md5"),as:UTF8.self).trimmingCharacters(in:.whitespacesAndNewlines).lowercased()==String(decoding:checksum,as:UTF8.self) else {throw ViewerError.invalid("Die G-Code-Prüfsumme der Quelldatei stimmt nicht.")}
        }
        let printPlate=XMLTree.Element("plate",configPlate.attributes);printPlate.children=configPlate.children+[XMLTree.Element("metadata",["key":"gcode_file","value":codePath])]
        let printModel=XMLTree.Element(model.tag,model.attributes);printModel.children=[printPlate]
        entries["Metadata/model_settings.config"]=document(printModel)
        entries["[Content_Types].xml"]=Data((types+"<Default Extension=\"gcode\" ContentType=\"application/octet-stream\"/><Default Extension=\"md5\" ContentType=\"text/plain\"/></Types>").utf8)
        entries[codePath]=instructions;entries[codePath+".md5"]=checksum
        try ZIPWriter.write(entries,to:packageURL)
        let plan=try BambuPrintPackage.read(packageURL,plate:plate,expectedGCode:codeURL)
        guard plan.gcodeSHA256==digest else {throw ViewerError.invalid("Die Druckaufbereitung hat den G-Code verändert.")}
        try plan.validateConfiguration(configurationURL)
        return Output(gcode:codeURL,package:packageURL,configuration:configurationURL,plate:plate)
    }
    private static func document(_ element:XMLTree.Element)->Data {
        func escape(_ value:String)->String {value.replacingOccurrences(of:"&",with:"&amp;").replacingOccurrences(of:"<",with:"&lt;").replacingOccurrences(of:">",with:"&gt;").replacingOccurrences(of:"\"",with:"&quot;").replacingOccurrences(of:"'",with:"&apos;")}
        func serialize(_ node:XMLTree.Element)->String {
            let attributes=node.attributes.keys.sorted().map {" \($0)=\"\(escape(node.attributes[$0]!))\""}.joined()
            return "<\(node.tag)\(attributes)>"+escape(node.text)+node.children.map(serialize).joined()+"</\(node.tag)>"
        }
        return Data(("<?xml version=\"1.0\" encoding=\"UTF-8\"?>"+serialize(element)).utf8)
    }
}

/// Stored ZIP entries are streamed to disk; no second full G-code-sized buffer.
enum ZIPWriter {
    static func write(_ entries:[String:Data],to url:URL) throws {
        guard !entries.isEmpty,entries.count<20_000,!FileManager.default.fileExists(atPath:url.path) else {throw ViewerError.invalid("Das ZIP-Ziel ist nicht neu.")}
        guard FileManager.default.createFile(atPath:url.path,contents:nil) else {throw CocoaError(.fileWriteUnknown)}
        let file=try FileHandle(forWritingTo:url);defer {try? file.close()}
        func u16(_ n:Int)->Data {Data([UInt8(n&255),UInt8((n>>8)&255)])}
        func u32(_ n:Int)->Data {u16(n&65535)+u16((n>>16)&65535)}
        var central=Data(),offset=0
        for name in entries.keys.sorted() {
            guard !name.hasPrefix("/"),!name.split(separator:"/").contains(".."),let bytes=entries[name],bytes.count<=256*1024*1024 else {throw ViewerError.invalid("Ungültiger ZIP-Eintrag.")}
            let filename=Data(name.utf8);guard filename.count<65536 else {throw ViewerError.invalid("Zu langer Dateiname im Druckpaket.")}
            let crc=bytes.withUnsafeBytes {buffer in Int(crc32(0,buffer.baseAddress?.assumingMemoryBound(to:Bytef.self),uInt(buffer.count)))}
            var header=Data()
            for field in [u32(0x04034b50),u16(20),u16(0x800),u16(0),u32(0),u32(crc),u32(bytes.count),u32(bytes.count),u16(filename.count),u16(0),filename] {header.append(field)}
            try file.write(contentsOf:header);try file.write(contentsOf:bytes)
            for field in [u32(0x02014b50),u16(20),u16(20),u16(0x800),u16(0),u32(0),u32(crc),u32(bytes.count),u32(bytes.count),u16(filename.count),u16(0),u16(0),u16(0),u16(0),u32(0),u32(offset),filename] {central.append(field)}
            offset += header.count+bytes.count
            guard offset<256*1024*1024 else {throw ViewerError.invalid("Das Druckpaket überschreitet 256 MB.")}
        }
        try file.write(contentsOf:central)
        var trailer=Data()
        for field in [u32(0x06054b50),u16(0),u16(0),u16(entries.count),u16(entries.count),u32(central.count),u32(offset),u16(0)] {trailer.append(field)}
        try file.write(contentsOf:trailer)
        try file.synchronize()
    }
}

/// Disk capacity is used only to avoid partially written local print packages.
/// Neither capacity nor any volume identifier is sent to Bambu or analytics.
enum LocalStorageBudget {
    static func check(at directory:URL,bytes:Int64) throws {
        let values=try directory.resourceValues(forKeys:[.volumeAvailableCapacityForImportantUsageKey,.volumeAvailableCapacityKey])
        let available=values.volumeAvailableCapacityForImportantUsage ?? values.volumeAvailableCapacity.map(Int64.init)
        if let available,available<bytes {throw ViewerError.invalid("Nicht genügend freier Speicher für das Druckpaket. Bitte Speicher auf diesem Gerät freigeben.")}
    }
}
