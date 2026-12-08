import Foundation
import CryptoKit

/// Metadata and executable bytes are read together. A filename or a selected
/// printer in the UI is never used to invent the sliced machine configuration.
struct BambuPrintPackage {
    struct Filament:Identifiable {
        let id:Int
        let type:String
        let color:String
        let nozzleDirection:Int?
        let nozzleGroups:[Int]
        let nozzleDiameter:Double?
    }
    let url:URL
    let sha256:String
    let plate:Int
    let printer:String
    let bed:String
    let nozzles:[String]
    let filamentTypes:[String]
    let filaments:[Filament]
    let gcodePath:String
    let gcodeSHA256:String

    static func digest(_ data:Data)->String {SHA256.hash(data:data).map {String(format:"%02x",$0)}.joined()}

    static func read(_ url:URL,plate:Int=1,expectedGCode:URL?=nil) throws ->Self {
        guard (1...1000).contains(plate),url.isFileURL,
              (try url.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? Int.max)<=256*1024*1024 else {
            throw ViewerError.invalid("Bitte ein lokales Bambu-Druckpaket unter 256 MB auswählen.")
        }
        let bytes=try Data(contentsOf:url,options:.mappedIfSafe),archive=try ModelArchive(data:bytes)
        func metadata(_ path:String) throws ->Data {
            guard let entry=archive.entries[path],entry.size<=4*1024*1024 else {
                throw ViewerError.invalid("Die geslicten Druckmetadaten fehlen oder sind zu groß.")
            }
            return try archive.read(path)
        }
        guard let config=try JSONSerialization.jsonObject(with:metadata("Metadata/project_settings.config")) as? [String:Any],
              let printer=config["printer_model"] as? String,!printer.isEmpty,
              let nozzles=config["nozzle_diameter"] as? [String],!nozzles.isEmpty,
              let types=config["filament_type"] as? [String],(1...16).contains(types.count) else {
            throw ViewerError.invalid("Das Paket enthält kein vollständiges geslictes Drucker- und Materialprofil.")
        }
        func fields(_ element:XMLTree.Element)->[String:String] {
            var values:[String:String]=[:]
            for entry in element.all("metadata") {
                if let key=entry.attr("key"),let value=entry.attr("value") {values[key]=value}
            }
            return values
        }
        let settings=try XMLTree.parse(metadata("Metadata/model_settings.config"))
        let matching=settings.all("plate").filter {fields($0)["plater_id"]==String(plate)}
        let gcode="Metadata/plate_\(plate).gcode"
        guard matching.count==1,fields(matching[0])["gcode_file"]==gcode,archive.entries[gcode] != nil else {
            throw ViewerError.invalid("Der G-Code ist keiner eindeutigen Druckplatte zugeordnet.")
        }
        let slices=try XMLTree.parse(metadata("Metadata/slice_info.config"))
        let sliced=slices.all("plate").filter {fields($0)["index"]==String(plate)}
        guard sliced.count==1 else {throw ViewerError.invalid("Die geslicten Platteninformationen sind nicht eindeutig.")}
        let mapping=(fields(sliced[0])["filament_maps"] ?? "").split(whereSeparator:\.isWhitespace).map {Int($0)}
        let colors=config["filament_colour"] as? [String] ?? []
        var seen=Set<Int>()
        let filaments=try sliced[0].all("filament").map {entry ->Filament in
            guard let id=Int(entry.attr("id") ?? ""),types.indices.contains(id-1),seen.insert(id).inserted else {
                throw ViewerError.invalid("Die geslicte Filamentzuordnung ist ungültig.")
            }
            guard let type=entry.attr("type"),!type.isEmpty,let color=entry.attr("color"),!color.isEmpty else {
                throw ViewerError.invalid("Materialtyp oder Farbe fehlen in den geslicten Plattenmetadaten.")
            }
            if colors.indices.contains(id-1),color.uppercased() != colors[id-1].uppercased() {throw ViewerError.invalid("Die Filamentfarbe stimmt nicht mit dem geslicten Profil überein.")}
            let groupText=(entry.attr("group_id") ?? "").split(separator:",",omittingEmptySubsequences:false).filter {!$0.isEmpty}
            let groups=groupText.compactMap {Int($0)}
            guard groups.count==groupText.count,groups.allSatisfy({$0>=0}) else {throw ViewerError.invalid("Die geslicten Düsengruppen sind ungültig.")}
            return Filament(id:id,type:type,color:color,
                nozzleDirection:mapping.indices.contains(id-1) ? mapping[id-1]:nil,
                nozzleGroups:groups,
                nozzleDiameter:entry.attr("nozzle_diameter").flatMap(Double.init))
        }
        guard !filaments.isEmpty else {throw ViewerError.invalid("Die Druckplatte enthält keine geslicten Filamentdaten.")}
        let instructions=try archive.read(gcode)
        guard !instructions.isEmpty else {throw ViewerError.invalid("Die Druckplatte enthält keinen G-Code.")}
        if let expectedGCode,try Data(contentsOf:expectedGCode,options:.mappedIfSafe) != instructions {
            throw ViewerError.invalid("Das Druckpaket gehört nicht zu diesem geslicten G-Code.")
        }
        return Self(url:url,sha256:digest(bytes),plate:plate,printer:printer,
            bed:config["curr_bed_type"] as? String ?? "",nozzles:nozzles,filamentTypes:types,
            filaments:filaments,gcodePath:gcode,gcodeSHA256:digest(instructions))
    }

    /// Re-read immediately before any transfer; stale selection state must not
    /// authorize different on-disk instructions after a file replacement.
    func verifyUnchanged() throws {
        let current=try Self.read(url,plate:plate)
        guard current.sha256==sha256,current.gcodeSHA256==gcodeSHA256 else {
            throw ViewerError.invalid("Das Druckpaket wurde verändert. Bitte erneut auswählen und prüfen.")
        }
    }

    func validateConfiguration(_ configuration:URL) throws {
        guard (try configuration.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? Int.max)<=16*1024*1024 else {throw ViewerError.invalid("Die Bambu-Transportkonfiguration ist zu groß.")}
        let archive=try ModelArchive(data:Data(contentsOf:configuration,options:.mappedIfSafe))
        guard !archive.entries.keys.contains(where:{$0.lowercased().hasSuffix(".gcode")}) else {throw ViewerError.invalid("Die separate Transportkonfiguration darf keinen ausführbaren G-Code enthalten.")}
        let model=try XMLTree.parse(archive.read("3D/3dmodel.model"))
        guard model.child("resources")?.all("object").isEmpty ?? true,model.child("build")?.all("item").isEmpty ?? true else {throw ViewerError.invalid("Die Transportkonfiguration enthält Quellgeometrie.")}
        let settings=try XMLTree.parse(archive.read("Metadata/model_settings.config"))
        let slices=try XMLTree.parse(archive.read("Metadata/slice_info.config"))
        guard settings.all("plate").count==1,slices.all("plate").count==1,
              settings.all("plate")[0].all("metadata").contains(where:{$0.attr("key")=="plater_id" && $0.attr("value")==String(plate)}),
              slices.all("plate")[0].all("metadata").contains(where:{$0.attr("key")=="index" && $0.attr("value")==String(plate)}),
              !settings.all("plate")[0].all("metadata").contains(where:{$0.attr("key")=="gcode_file"}) else {throw ViewerError.invalid("Die Transportkonfiguration passt nicht zur ausgewählten Druckplatte.")}
        let printArchive=try ModelArchive(data:Data(contentsOf:url,options:.mappedIfSafe))
        guard try archive.read("Metadata/project_settings.config")==printArchive.read("Metadata/project_settings.config"),
              try archive.read("Metadata/slice_info.config")==printArchive.read("Metadata/slice_info.config") else {throw ViewerError.invalid("Transportkonfiguration und Druckpaket haben unterschiedliche Slicing-Einstellungen.")}
    }
}
