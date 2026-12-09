import Foundation

/// Transport values come from emitted slicing metadata, never the active UI
/// printer preset. Channel ids here match DruckWerk's zero-based rule inputs.
struct BambuDispatchDescriptor {
    let machine:String
    let bedType:String
    let nozzleIds:[Int]
    let nozzlesInfo:String
    let requiresNozzleMapping:Bool
    let nozzleContext:[String:Any]
    let filaments:[[String:Any]]
    let filamentCount:Int
    var ruleValue:[String:Any] {
        ["machineModel":machine,"bedType":bedType,"nozzleIds":nozzleIds,"nozzlesInfo":nozzlesInfo,
         "requiresNozzleMapping":requiresNozzleMapping,"nozzleContext":nozzleContext]
    }
    static func canonicalMachine(_ value:String)->String {
        ["X1 Carbon":"Bambu Lab X1 Carbon","BL-P001":"Bambu Lab X1 Carbon","X1C":"Bambu Lab X1 Carbon","O1D":"Bambu Lab H2D","H2D":"Bambu Lab H2D",
         "O1C":"Bambu Lab H2C","O1C2":"Bambu Lab H2C","H2C":"Bambu Lab H2C","N6":"Bambu Lab X2D","X2D":"Bambu Lab X2D"][value] ?? value
    }
    static func preferredPrinter(for machine:String,among printers:[BambuPrinter],preferredID:String?)->String {
        let matches=printers.filter {canonicalMachine($0.model)==canonicalMachine(machine)}
        if let preferredID,matches.contains(where:{$0.id==preferredID && $0.online}) {return preferredID}
        return matches.first(where:{$0.online})?.id ?? matches.first?.id ?? ""
    }
    static func json(_ value:Any) throws ->String {
        String(decoding:try JSONSerialization.data(withJSONObject:value,options:[.sortedKeys,.withoutEscapingSlashes]),as:UTF8.self)
    }
    static func read(_ package:BambuPrintPackage) throws ->Self {
        let bytes=try Data(contentsOf:package.url,options:.mappedIfSafe)
        guard BambuPrintPackage.digest(bytes)==package.sha256 else {throw ViewerError.invalid("Das Druckpaket wurde verändert. Bitte erneut auswählen.")}
        let archive=try ModelArchive(data:bytes)
        guard let config=try JSONSerialization.jsonObject(with:archive.read("Metadata/project_settings.config")) as? [String:Any] else {throw ViewerError.invalid("Die geslicten Druckeinstellungen fehlen.")}
        let machine=canonicalMachine(package.printer)
        guard ["Bambu Lab X1 Carbon","Bambu Lab H2D","Bambu Lab H2C","Bambu Lab X2D"].contains(machine) else {throw ViewerError.invalid("Dieses Druckermodell ist für den Cloud-Versand noch nicht eingerichtet.")}
        guard let bed=["High Temp Plate":"hot_plate","Textured PEI Plate":"textured_plate","Cool Plate":"cool_plate","Engineering Plate":"eng_plate","Supertack Plate":"supertack_plate","3D Effect Plate":"3d_effect_plate"][package.bed] else {throw ViewerError.invalid("Der geslicte Druckplattentyp ist nicht eindeutig. Bitte mit der tatsächlich eingelegten Platte neu slicen.")}
        let diameters=package.nozzles.compactMap(Double.init)
        let dual=machine != "Bambu Lab X1 Carbon"
        guard diameters.count==(dual ? 2:1),diameters.allSatisfy({[0.2,0.4,0.6,0.8].contains($0)}) else {throw ViewerError.invalid("Die geslicte Düsenkonfiguration ist nicht eindeutig.")}
        let tree=try XMLTree.parse(archive.read("Metadata/slice_info.config"))
        let plates=tree.all("plate").filter {$0.all("metadata").contains {$0.attr("key")=="index" && $0.attr("value")==String(package.plate)}}
        guard plates.count==1 else {throw ViewerError.invalid("Die geslicte Düsenbelegung dieser Platte fehlt.")}
        var fields:[String:String]=[:]
        for entry in plates[0].all("metadata") {if let key=entry.attr("key"),let value=entry.attr("value") {fields[key]=value}}
        let count=package.filamentTypes.count
        let mapping=(fields["filament_maps"] ?? "").split(whereSeparator:\.isWhitespace).compactMap {Int($0)}
        guard !dual || (mapping.count==count && mapping.allSatisfy({[1,2].contains($0)})) else {throw ViewerError.invalid("Die geslicte Links-/Rechts-Zuordnung fehlt.")}
        let nozzleIds=dual ? mapping.map {$0==1 ? 1:0}:Array(repeating:0,count:count)
        let volumes=config["nozzle_volume_type"] as? [String] ?? []
        let cloudFlows=["Standard":"standard_flow","High Flow":"high_flow","TPU High Flow":"tpu_high_flow","E3D High Flow":"e3d_high_flow"]
        guard !dual || (volumes.count==2 && volumes.allSatisfy({cloudFlows[$0] != nil})) else {throw ViewerError.invalid("Die geslicten Düsen-Durchflussprofile fehlen.")}
        let nozzleInfo:[[String:Any]]=dual ? diameters.enumerated().map {i,diameter in ["id":1-i,"type":NSNull(),"flowSize":cloudFlows[volumes[i]]!,"diameter":diameter]}:[]
        let ids=config["filament_ids"] as? [String] ?? []
        let settings=config["filament_settings_id"] as? [String] ?? []
        var contextFilaments:[[String:Any]]=[],filaments:[[String:Any]]=[]
        for entry in plates[0].all("filament") {
            guard let oneBased=Int(entry.attr("id") ?? ""),oneBased>0,oneBased<=count else {throw ViewerError.invalid("Die geslicte Material-ID ist ungültig.")}
            let channel=oneBased-1,profile=entry.attr("tray_info_idx") ?? ""
            if ids.indices.contains(channel),!profile.isEmpty,ids[channel] != profile {throw ViewerError.invalid("Materialprofil und geslicte Platte widersprechen sich.")}
            filaments.append(["id":String(channel),"type":entry.attr("type") ?? "","color":entry.attr("color") ?? "",
                              "filamentId":profile,"settingId":settings.indices.contains(channel) ? settings[channel]:""])
            if dual {
                guard let group=Int(entry.attr("group_id") ?? ""),group>=0,group<=31,
                      let diameter=Double(entry.attr("nozzle_diameter") ?? ""),let volume=entry.attr("volume_type"),cloudFlows[volume] != nil else {throw ViewerError.invalid("Die native Düsengruppe ist unvollständig. Bitte neu slicen.")}
                contextFilaments.append(["channel":channel,"direction":mapping[channel],"group":group,"diameter":diameter,"volume":volume])
            }
        }
        let requires=machine=="Bambu Lab H2C" && mapping.contains(2)
        var sequence:[Int]=[]
        if requires {
            let code=String(decoding:try archive.read(package.gcodePath),as:UTF8.self)
            for line in code.split(whereSeparator:\.isNewline) {
                let (command,_)=try GCodeReader.tokenize(line)
                if command.first=="T",let channel=Int(command.dropFirst()),(0..<count).contains(channel),sequence.last != channel {
                    sequence.append(channel)
                    guard sequence.count<=100_000 else {throw ViewerError.invalid("Die Filamentwechsel-Reihenfolge ist für diesen Versandweg zu groß.")}
                }
            }
        }
        return Self(machine:machine,bedType:bed,nozzleIds:nozzleIds,nozzlesInfo:dual ? try json(nozzleInfo):"",
                    requiresNozzleMapping:requires,nozzleContext:["dynamic":fields["enable_filament_dynamic_map"]=="true","filaments":contextFilaments,"sequence":sequence],filaments:filaments,filamentCount:count)
    }

    func mappingPayload(rows:[[String:Any]],slots:[[String:Any]]) throws ->[String] {
        var a:[Int]=[],b:[[String:Int]]=[],c:[[String:Any]]=[]
        for channel in 0..<filamentCount {
            guard let filament=filaments.first(where:{$0["id"] as? String==String(channel)}) else {
                a.append(-1);b.append(["ams_id":255,"slot_id":255]);c.append(["ams":-1,"targetColor":"","filamentId":"","filamentType":""]);continue
            }
            guard let row=rows.first(where:{$0["id"] as? String==String(channel)}),let selected=row["selectedSlotId"] as? String,
                  let slot=slots.first(where:{$0["id"] as? String==selected}),let ams=slot["amsId"] as? Int,let tray=slot["slotId"] as? Int else {throw ViewerError.invalid("Bitte jedem Filament ein aktuelles AMS-Fach zuordnen.")}
            let dual=machine != "Bambu Lab X1 Carbon",index:Int
            if dual {
                if (0...15).contains(ams),(0...3).contains(tray) {index=ams*4+tray}
                else if (128...135).contains(ams),tray==0 {index=ams}
                else {throw ViewerError.invalid("Die AMS-Adresse wird für diesen Drucker nicht unterstützt.")}
                guard slot["extruderId"] as? Int==nozzleIds[channel] else {throw ViewerError.invalid("Das AMS-Fach gehört zur anderen oder zu einer unbekannten Düse.")}
            } else {
                guard (0...3).contains(ams),(0...3).contains(tray) else {throw ViewerError.invalid("Die AMS-Adresse wird vom X1C nicht unterstützt.")};index=ams*4+tray
            }
            guard let target=slot["color"] as? String,let source=filament["color"] as? String,let profile=filament["filamentId"] as? String,let type=filament["type"] as? String else {throw ViewerError.invalid("Die Materialzuordnung ist unvollständig.")}
            a.append(index);b.append(["ams_id":ams,"slot_id":tray]);c.append(["ams":index,"sourceColor":String(source.trimmingCharacters(in:CharacterSet(charactersIn:"#")).prefix(6))+"FF","targetColor":String(target.prefix(6))+"FF","filamentId":profile,"filamentType":type,"nozzleId":nozzleIds[channel]])
        }
        return try [Self.json(a),Self.json(b),Self.json(c)]
    }
}
