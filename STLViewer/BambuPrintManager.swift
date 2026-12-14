import Foundation
import Combine
import UIKit

struct BambuPrintOptions {
    var bedLeveling=true,flowCalibration=false,vibrationCalibration=false,firstLayerInspection=false,timelapse=false,offsetCalibration=false
    var wire:String {[bedLeveling,flowCalibration,vibrationCalibration,firstLayerInspection,timelapse,offsetCalibration].map {$0 ? "1":"0"}.joined()}
}
struct BambuPrintReceipt:Codable,Identifiable {
    let id:UUID,created:Date,printerID:String,printerName:String,filename:String,packageSHA256:String,jobName:String
    var state:String
}

@MainActor final class BambuPrintManager:ObservableObject {
    enum Phase:String {case idle,connecting,ready,checking,sending,accepted,confirmed,cancelled,failed,unknown}
    @Published private(set) var phase:Phase = .idle
    @Published private(set) var message=""
    @Published private(set) var error:String?
    @Published private(set) var descriptor:BambuDispatchDescriptor?
    @Published private(set) var printer:BambuPrinter?
    @Published private(set) var receipt:BambuPrintReceipt?
    @Published var assignments:[[String:Any]]=[]
    @Published var acknowledgedUncertain=false
    @Published var options=BambuPrintOptions()
    let live=BambuLivePrinter()
    private var watch:AnyCancellable?
    private let runtime=BambuLocalNetworkRuntime()
    private var task:Task<Void,Never>?
    private var package:BambuPrintPackage?,configuration:URL?,configurationHash:String?,root:URL?
    private var owner:BambuSession?,userID:String?,cloud:BambuCloudStore?
    private var rules:BambuDispatchRules?
    private var nozzleReply:CheckedContinuation<Data,Error>?
    private var background:UIBackgroundTaskIdentifier = .invalid
    private var goDate:Date?
    private var generation=UUID()
    private var presentation:(package:URL,configuration:URL,plate:Int)?
    func matches(package:URL,configuration:URL,plate:Int)->Bool {
        guard let presentation else {return false}
        return presentation.package==package.standardizedFileURL && presentation.configuration==configuration.standardizedFileURL && presentation.plate==plate
    }
    nonisolated static func permitsDestinationChange(active:Bool,ownsPresentation:Bool,passedStart:Bool,phase:Phase)->Bool {
        !active || (ownsPresentation && !passedStart && ![.checking,.sending,.accepted,.confirmed,.unknown].contains(phase))
    }
    var busy:Bool {[.connecting,.checking,.sending].contains(phase)}
    var connectionActive:Bool {runtime.busy || phase == .connecting}
    var hasPassedStartGate:Bool {goDate != nil && runtime.goSent}
    var hasUncertainReceipt:Bool {["sending","accepted","unknown"].contains(receipt?.state ?? "")}
    init() {
        watch=live.objectWillChange.sink {[weak self] _ in self?.objectWillChange.send()}
        if let folder=try? FileManager.default.url(for:.applicationSupportDirectory,in:.userDomainMask,appropriateFor:nil,create:false).appendingPathComponent("PrintJobs"),
           let files=try? FileManager.default.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil) {
            let records=files.filter {$0.pathExtension=="json"}.compactMap {url ->BambuPrintReceipt? in
                guard let size=try? url.resourceValues(forKeys:[.fileSizeKey]).fileSize,size<16*1024,let data=try? Data(contentsOf:url) else {return nil}
                return try? JSONDecoder().decode(BambuPrintReceipt.self,from:data)
            }
            if var latest=records.max(by:{$0.created<$1.created}),["sending","accepted","unknown"].contains(latest.state) {
                latest.state="unknown";receipt=latest;phase = .unknown;message="Ein früherer Versand ist noch nicht eindeutig bestätigt. Bitte zuerst den Drucker prüfen."
            }
        }
    }

    func connect(packageURL:URL,configuration:URL,plate:Int=1,printer:BambuPrinter,cloud:BambuCloudStore) {
        guard !connectionActive && ![.checking,.sending].contains(phase) else {error="Die vorherige Verbindung wird noch beendet. Bitte kurz warten.";return}
        guard !hasUncertainReceipt || acknowledgedUncertain else {error="Bitte den vorherigen Auftrag am Drucker prüfen und die erneute Vorbereitung freigeben.";return}
        let token=UUID();generation=token
        guard let credentials=cloud.credentials,let uid=cloud.userID,cloud.owns(credentials,userID:uid) else {error="Bitte zuerst das Bambu-Konto verbinden.";return}
        presentation=(packageURL.standardizedFileURL,configuration.standardizedFileURL,plate)
        self.cloud=cloud;owner=credentials;userID=uid;self.printer=printer;self.configuration=configuration
        phase = .connecting;message="Druckmodul laden …";error=nil;assignments=[];receipt=nil;goDate=nil
        task=Task {
            defer {if generation==token {nozzleReply?.resume(throwing:CancellationError());nozzleReply=nil};objectWillChange.send()}
            do {
                let plan=try BambuPrintPackage.read(packageURL,plate:plate)
                try plan.validateConfiguration(configuration)
                let descriptor=try BambuDispatchDescriptor.read(plan)
                guard descriptor.machine==BambuDispatchDescriptor.canonicalMachine(printer.model) else {throw ViewerError.invalid("Die Datei ist für \(descriptor.machine) geslict. Bitte mit dem Profil dieses Druckers neu slicen.")}
                package=plan;self.descriptor=descriptor;configurationHash=BambuPrintPackage.digest(try Data(contentsOf:configuration));rules=try BambuDispatchRules()
                root=try await Task.detached(priority:.utility) {try BambuLocalNetworkRuntime.prepareRoot()}.value
                guard generation==token,!Task.isCancelled else {return}
                guard let root else {throw ViewerError.invalid("Das Druckmodul konnte nicht vorbereitet werden.")}
                try ensureOwner()
                live.start(credentials:credentials,userID:uid,printer:printer)
                let result=try await runtime.run(root:root,userID:uid,region:credentials.region,printerID:printer.id,authenticate:{[weak self] in
                    guard let self,self.generation==token else {throw BambuCloudError.expired};try self.ensureOwner();return try await cloud.verifiedTransportLogin()
                },receive:{[weak self] event in guard let self,self.generation==token else {return};try await self.receive(event)})
                guard generation==token else {return}
                if phase == .sending || (hasPassedStartGate && ![.accepted,.confirmed].contains(phase)) {phase = .unknown;message="Versandstatus unklar. Bitte den Drucker prüfen, bevor du erneut sendest.";try? persist("unknown")}
                else if ![.accepted,.confirmed,.cancelled,.failed,.unknown].contains(phase) {throw ViewerError.invalid(BambuLocalNetworkRuntime.failureMessage(for:result))}
            } catch {
                if generation==token,phase != .cancelled {let sent=hasPassedStartGate;self.error=error.localizedDescription;phase=sent ? .unknown:.failed;message=sent ? "Möglicherweise wurde der Auftrag bereits übergeben. Druckerstatus prüfen.":"Verbindung konnte nicht abgeschlossen werden.";if hasPassedStartGate {try? persist("unknown")}}
            }
            endBackground()
        }
    }
    private func receive(_ event:BambuLocalNetworkRuntime.Event) async throws {
        switch event {
        case .loading(let phase):
            if self.phase == .connecting {message=phase<4 ? "Druckmodul laden …":phase<6 ? "Bambu-Konto verbinden …":"Drucker verbinden …"}
        case .ready:
            guard phase == .connecting,!runtime.goSent else {throw ViewerError.invalid("Unerwartete Antwort des Druckmoduls.")}
            try ensureOwner();phase = .ready;message="Drucker verbunden. Materialzuordnung prüfen."
            refreshInventory()
        case .authenticationRejected(let status):throw ViewerError.invalid("Bambu hat die Druckverbindung abgelehnt (Status \(status)). Bitte das Konto erneut verbinden.")
        case .stage(let stage,let code):
            if runtime.goSent {phase = .sending;message=[0:"Druckauftrag vorbereiten …",1:"Druckdatei hochladen …",2:"Cloud-Übertragung prüfen …",3:"An Drucker senden …",4:"Druckauftrag speichern …",5:"Auf Druckerbestätigung warten …",6:"Übertragung abgeschlossen."][stage] ?? "Auftrag übertragen …";if stage==7 {error="Bambu meldet einen Übertragungsfehler (\(code))."}}
        case .nozzles(let data):
            let pending=nozzleReply;nozzleReply=nil;pending?.resume(returning:data)
        case .result(let code):
            guard runtime.goSent,receipt != nil else {throw ViewerError.invalid("Eine Druckantwort wurde ohne Druckauftrag empfangen.")}
            if code==0 {phase = .accepted;message="An Bambu übergeben. Druckerbestätigung wird geprüft …";try persist("accepted");Task {await confirmPrinterJob()}}
            else {phase = .unknown;message="Der Ausgang der Übertragung ist unklar. Drucker prüfen; nicht automatisch erneut senden.";error="Bambu-Übertragung: \(code)";try persist("unknown")}
        }
    }
    func refreshInventory() {
        guard let owner,let userID,let printer,ownsAccount else {return}
        live.start(credentials:owner,userID:userID,printer:printer)
    }
    var ownsAccount:Bool {guard let owner,let userID,let cloud else {return false};return cloud.owns(owner,userID:userID)}
    private func ensureOwner() throws {guard ownsAccount else {throw BambuCloudError.expired}}

    func preflight() throws ->(rows:[[String:Any]],slots:[[String:Any]],issues:[String],valid:Bool) {
        guard let descriptor,let package,let rules else {return ([],[],["Druckdatei wird vorbereitet."],false)}
        let status=live.status
        let slots=try rules.call("filament-mapping.js","amsSlots",[status?.raw ?? [:]]) as? [[String:Any]] ?? []
        let result=try rules.call("filament-mapping.js","previewFilamentMapping",[["filaments":descriptor.filaments,"slots":slots,"assignments":assignments,"fresh":status?.inventoryIsFresh() == true,"savedArtifactSHA256":package.sha256]]) as? [String:Any] ?? [:]
        let rows=result["rows"] as? [[String:Any]] ?? []
        var issues=(result["issues"] as? [[String:Any]] ?? []).compactMap {$0["message"] as? String}
        if issues.isEmpty {do {_ = try descriptor.mappingPayload(rows:rows,slots:slots)} catch {issues.append(error.localizedDescription)}}
        if let status {
            if !["IDLE","FINISH"].contains(status.state ?? "") {issues.append("Der Drucker muss bereit sein.")}
        } else {issues.append("Aktuellen Druckerstatus lesen …")}
        if let status,issues.isEmpty {
            func number(_ value:Any?)->Double? {(value as? NSNumber)?.doubleValue ?? (value as? String).flatMap(Double.init)}
            if descriptor.machine=="Bambu Lab X1 Carbon" {
                if let actual=number(status.raw["nozzle_diameter"]),let expected=package.nozzles.first.flatMap(Double.init) {
                    if abs(actual-expected)>0.001 {issues.append("Die am Drucker gemeldete Düsengröße passt nicht zur Datei. Bitte neu slicen.")}
                } else {issues.append("Der Drucker hat noch keine eindeutige Düsengröße gemeldet. Status aktualisieren.")}
            } else {
                let device=status.raw["device"] as? [String:Any],nozzle=device?["nozzle"] as? [String:Any],info=nozzle?["info"] as? [[String:Any]] ?? []
                let fresh=status.nozzleInventoryAt.map {Date().timeIntervalSince($0)>=0 && Date().timeIntervalSince($0)<60} ?? false
                if !fresh {issues.append("Die aktuelle Düsenbelegung fehlt. Status aktualisieren.")}
                else {
                    for id in Set(descriptor.nozzleIds) where descriptor.machine != "Bambu Lab H2C" || id==1 {
                        let expected=Double(package.nozzles[id==1 ? 0:1])
                        guard let physical=info.first(where:{number($0["id"])==Double(id)}),let actual=number(physical["diameter"]),let expected,abs(actual-expected)<0.001 else {issues.append("Die physische Düsengröße passt nicht zur geslicten Datei.");continue}
                    }
                }
            }
        }
        if !ownsAccount {issues.append("Die Bambu-Anmeldung wurde geändert.")}
        return (rows,slots,issues,issues.isEmpty && result["valid"] as? Bool==true)
    }
    func select(filament:String,slot:String) {
        assignments.removeAll {$0["filamentId"] as? String==filament}
        if !slot.isEmpty {assignments.append(["filamentId":filament,"slotId":slot])}
    }
    func confirmColour(_ yes:Bool,filament:String,slot:String) {
        if !assignments.contains(where:{$0["filamentId"] as? String==filament}) {select(filament:filament,slot:slot)}
        if let i=assignments.firstIndex(where:{$0["filamentId"] as? String==filament}) {assignments[i]["confirmColorChange"]=yes}
    }
    func confirmProfile(_ yes:Bool,filament:String,slot:String) throws {
        guard let rules,let package,let descriptor,let item=descriptor.filaments.first(where:{$0["id"] as? String==filament}),
              let physical=try preflight().slots.first(where:{$0["id"] as? String==slot}) else {return}
        if !assignments.contains(where:{$0["filamentId"] as? String==filament}) {select(filament:filament,slot:slot)}
        if let i=assignments.firstIndex(where:{$0["filamentId"] as? String==filament}) {
            assignments[i]["savedProfileSignature"]=yes ? try rules.call("filament-mapping.js","savedProfileSignature",[package.sha256,item,physical]):NSNull()
        }
    }
    private func ensureChecking(_ token:UUID) throws {
        guard generation==token,phase == .checking,!Task.isCancelled else {throw CancellationError()}
        try ensureOwner()
    }
    func startPrint(expectedPackage:URL,configuration expectedConfiguration:URL,plate:Int) {
        guard matches(package:expectedPackage,configuration:expectedConfiguration,plate:plate),phase == .ready else {return}
        let token=generation
        phase = .checking;error=nil;message="Druckdatei und aktuelle Belegung prüfen …"
        Task {
            do {
                try ensureOwner();guard let package,let configuration,let descriptor,let printer,let owner,let cloud,let rules,let root else {throw BambuCloudError.expired}
                // Fresh REST identity and binding, then a new complete MQTT snapshot.
                _ = try await cloud.verifiedTransportLogin()
                try ensureChecking(token)
                let bound=try await BambuCloudAPI().printers(owner);try ensureChecking(token)
                guard bound.contains(where:{$0.id==printer.id && $0.online && $0.model==printer.model}) else {throw ViewerError.invalid("Der Drucker ist nicht mehr mit diesem Konto online verbunden.")}
                refreshInventory()
                for _ in 0..<100 {try ensureChecking(token);if live.status?.inventoryIsFresh()==true {break};try await Task.sleep(nanoseconds:200_000_000)}
                try ensureChecking(token)
                let pre=try preflight();guard pre.valid else {throw ViewerError.invalid(pre.issues.joined(separator:"\n"))}
                let payload=try descriptor.mappingPayload(rows:pre.rows,slots:pre.slots)
                let scope=try BambuDispatchDescriptor.json(["rows":pre.rows,"slots":pre.slots])
                var nozzleMapping=""
                if descriptor.requiresNozzleMapping {
                    guard let raw=live.status?.raw,let request=try rules.call("nozzle-mapping.js","nozzleMappingRequest",[descriptor.ruleValue,pre.rows,pre.slots,raw]) as? [String:Any],let body=request["body"] as? [String:Any] else {throw ViewerError.invalid("Die aktuelle H2C-Düsenbelegung fehlt.")}
                    let sequence=String(UInt64.random(in:100_000...999_999_999_999))
                    let topology=try rules.call("nozzle-mapping.js","nozzleTopologyFingerprint",[raw]) as? String
                    try ensureChecking(token)
                    let reply=try await withCheckedThrowingContinuation {continuation in
                        nozzleReply=continuation
                        do {try runtime.send(["QUERY_NOZZLES",sequence,try BambuDispatchDescriptor.json(body)])} catch {nozzleReply=nil;continuation.resume(throwing:error)}
                    }
                    try ensureChecking(token)
                    guard let object=try JSONSerialization.jsonObject(with:reply) as? [String:Any],let response=object["print"] as? [String:Any],
                          String(describing:response["sequence_id"] ?? "")==sequence,
                          response["command"] as? String=="get_auto_nozzle_mapping" else {throw ViewerError.invalid("Die Düsenantwort gehört nicht zu diesem Auftrag.")}
                    let mapping=try rules.call("nozzle-mapping.js","parseNozzleMapping",[response,request]) as? [Int] ?? []
                    for entry in descriptor.nozzleContext["filaments"] as? [[String:Any]] ?? [] {
                        let dynamic=descriptor.nozzleContext["dynamic"] as? Bool==true
                        guard let index=entry[dynamic ? "group":"channel"] as? Int,mapping.indices.contains(index),let direction=entry["direction"] as? Int,
                              (direction==1 ? mapping[index]==1:([0]+Array(16...31)).contains(mapping[index])) else {throw ViewerError.invalid("Die H2C-Düsenbelegung passt nicht zur geslicten Datei.")}
                    }
                    guard let current=live.status?.raw,try rules.call("nozzle-mapping.js","nozzleTopologyFingerprint",[current]) as? String==topology else {throw ViewerError.invalid("Die Hotend-Belegung wurde inzwischen geändert.")}
                    nozzleMapping=try BambuDispatchDescriptor.json(mapping)
                }
                let final=try preflight()
                guard generation==token,phase == .checking,final.valid,try BambuDispatchDescriptor.json(["rows":final.rows,"slots":final.slots])==scope else {throw ViewerError.invalid("Die Materialbelegung wurde inzwischen geändert. Bitte erneut prüfen.")}
                try ensureOwner()
                let bytes=try Data(contentsOf:package.url),config=try Data(contentsOf:configuration)
                guard BambuPrintPackage.digest(bytes)==package.sha256,BambuPrintPackage.digest(config)==configurationHash else {throw ViewerError.invalid("Die Druckdateien wurden inzwischen verändert.")}
                try package.validateConfiguration(configuration)
                let id=UUID(),folder=root.appendingPathComponent("jobs/"+id.uuidString.lowercased())
                try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.protectionKey:FileProtectionType.complete])
                try LocalStorageBudget.check(at:folder,bytes:Int64(bytes.count)+Int64(config.count)+32*1024*1024)
                try bytes.write(to:folder.appendingPathComponent("print.3mf"),options:[.atomic,.completeFileProtection]);try config.write(to:folder.appendingPathComponent("config.3mf"),options:[.atomic,.completeFileProtection])
                var title=""
                for character in package.url.deletingPathExtension().lastPathComponent {
                    guard character.unicodeScalars.allSatisfy({!CharacterSet.controlCharacters.contains($0)}) else {continue}
                    if title.utf8.count+String(character).utf8.count>40 {break};title.append(character)
                }
                if title.isEmpty {title="STL Viewer"}
                title += " · SV-"+id.uuidString.lowercased().prefix(12)
                receipt=BambuPrintReceipt(id:id,created:Date(),printerID:printer.id,printerName:printer.name,filename:package.url.lastPathComponent,packageSHA256:package.sha256,jobName:title,state:"sending")
                acknowledgedUncertain=false;try persist("sending");goDate=Date();beginBackground()
                try runtime.sendGo(["GO5","/jobs/\(id.uuidString.lowercased())/print.3mf","/jobs/\(id.uuidString.lowercased())/config.3mf",title,String(package.plate)]+payload+[descriptor.bedType,descriptor.nozzlesInfo,nozzleMapping,id.uuidString.lowercased(),options.wire],token:id)
                phase = .sending;message="Druckdatei hochladen …"
            } catch {
                if generation==token,phase != .cancelled {self.error=error.localizedDescription;phase=runtime.goSent ? .unknown:.ready;message=runtime.goSent ? "Versandstatus unklar. Drucker prüfen.":"Bitte die Druckzuordnung prüfen.";if runtime.goSent {try? persist("unknown")}}
            }
        }
    }
    func cancel() {
        let sent=hasPassedStartGate;generation=UUID();task?.cancel()
        runtime.cancel();nozzleReply?.resume(throwing:CancellationError());nozzleReply=nil
        if sent {phase = .unknown;message="Abbruch angefordert. Bitte prüfen, ob der Drucker den Auftrag bereits angenommen hat.";try? persist("unknown")}
        else {phase = .cancelled;message="Verbindung beendet."}
        live.stop()
    }
    private func confirmPrinterJob() async {
        guard let receipt,let date=goDate else {return}
        for _ in 0..<150 {
            guard self.receipt?.id==receipt.id,ownsAccount else {return}
            if let status=live.status,let received=status.receivedAt,received>=date,status.job==receipt.jobName,["PREPARE","RUNNING","PAUSE","FINISH"].contains(status.state ?? "") {
                phase = .confirmed;message="Auf dem Drucker angekommen: \(printer?.name ?? "Bambu-Drucker").";try? persist("confirmed");endBackground();return
            }
            try? await Task.sleep(nanoseconds:200_000_000)
        }
        if phase == .accepted {message="An Bambu übergeben. Eine eindeutige Jobmeldung des Druckers steht noch aus.";endBackground()}
    }
    private func persist(_ state:String) throws {
        guard var receipt else {return};receipt.state=state;self.receipt=receipt
        let folder=try FileManager.default.url(for:.applicationSupportDirectory,in:.userDomainMask,appropriateFor:nil,create:true).appendingPathComponent("PrintJobs")
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.protectionKey:FileProtectionType.complete])
        var location=folder;var values=URLResourceValues();values.isExcludedFromBackup=true;try location.setResourceValues(values)
        try JSONEncoder().encode(receipt).write(to:folder.appendingPathComponent(receipt.id.uuidString.lowercased()+".json"),options:[.atomic,.completeFileProtection])
    }
    private func beginBackground() {guard background == .invalid else {return};background=UIApplication.shared.beginBackgroundTask(withName:"Bambu-Druckversand") {[weak self] in Task {@MainActor in self?.cancel();self?.endBackground()}}}
    private func endBackground() {if background != .invalid {UIApplication.shared.endBackgroundTask(background);background = .invalid}}
}
