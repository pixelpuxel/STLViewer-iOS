import Foundation
import Network
import Combine

/// MQTT 3.1.1 wire format. Bound frame sizes before buffering complete packets.
/// This client publishes only a status request, never a printer start command.
enum BambuMQTT {
    struct Packet {let header:UInt8;let payload:Data}
    struct Decoder {
        private var buffer=Data()
        mutating func append(_ bytes:Data) throws ->[Packet] {
            guard buffer.count+bytes.count<=2*1024*1024 else {throw BambuTelemetryError.invalidPacket}
            buffer.append(bytes)
            var packets:[Packet]=[],offset=0
            while buffer.count-offset>=2 {
                let start=offset,header=buffer[offset];offset+=1
                var length=0,multiplier=1,complete=false
                for index in 0..<4 {
                    guard offset<buffer.count else {buffer=Data(buffer[start...]);return packets}
                    let byte=Int(buffer[offset]);offset+=1;length+=(byte&127)*multiplier
                    guard length<=1024*1024 else {throw BambuTelemetryError.invalidPacket}
                    if byte&128==0 {complete=true;break}
                    guard index<3 else {throw BambuTelemetryError.invalidPacket}
                    multiplier*=128
                }
                guard complete else {throw BambuTelemetryError.invalidPacket}
                guard buffer.count-offset>=length else {buffer=Data(buffer[start...]);return packets}
                packets.append(Packet(header:header,payload:buffer.subdata(in:offset..<(offset+length))))
                offset+=length
            }
            buffer=Data(buffer.dropFirst(offset));return packets
        }
    }
    static func word(_ value:Int)->Data {Data([UInt8((value>>8)&255),UInt8(value&255)])}
    static func string(_ value:String) throws ->Data {
        let data=Data(value.utf8)
        guard data.count<=65535,!value.contains("\0") else {throw BambuTelemetryError.invalidPacket}
        return word(data.count)+data
    }
    static func packet(_ header:UInt8,_ payload:Data)->Data {
        var count=payload.count,bytes=Data([header])
        repeat {let next=count%128;count/=128;bytes.append(UInt8(next|(count>0 ? 128:0)))} while count>0
        bytes.append(payload);return bytes
    }
    static func connect(client:String,user:String,token:String) throws ->Data {
        try packet(0x10,string("MQTT")+Data([4,0xc2,0,60])+string(client)+string(user)+string(token))
    }
    static func subscribe(id:Int,topic:String) throws ->Data {try packet(0x82,word(id)+string(topic)+Data([0]))}
    static func statusRequest(serial:String) throws ->Data {
        let json:[String:Any]=["pushing":["command":"pushall","sequence_id":String(Int(Date().timeIntervalSince1970*1000)),"version":1,"push_target":1]]
        return try packet(0x30,string("device/\(serial)/request")+JSONSerialization.data(withJSONObject:json))
    }
    static func publication(_ packet:Packet) throws ->(topic:String,body:Data,ack:Data?) {
        let data=packet.payload
        guard packet.header>>4==3,data.count>=2 else {throw BambuTelemetryError.invalidPacket}
        let length=Int(data[0])*256+Int(data[1]),qos=(packet.header>>1)&3
        guard length>0,data.count>=2+length,qos<=1,
              let topic=String(data:data.subdata(in:2..<(2+length)),encoding:.utf8) else {throw BambuTelemetryError.invalidPacket}
        var offset=2+length,ack:Data?
        if qos==1 {
            guard data.count>=offset+2 else {throw BambuTelemetryError.invalidPacket}
            ack=Data([0x40,2,data[offset],data[offset+1]]);offset+=2
        }
        return (topic,Data(data.dropFirst(offset)),ack)
    }
}

enum BambuTelemetryError:LocalizedError {
    case invalidPacket,rejected(Int),disconnected,timeout
    var errorDescription:String? {switch self {
    case .invalidPacket:return "Die Bambu-Statusdaten sind unvollständig oder ungültig."
    case .rejected(let code):return "Bambu hat die Statusverbindung abgelehnt (Code \(code)). Bitte erneut anmelden."
    case .disconnected:return "Die Live-Verbindung zu Bambu wurde getrennt."
    case .timeout:return "Bambu antwortet nicht auf die Statusverbindung."
    }}
}

struct BambuPrinterStatus {
    struct Slot:Identifiable {
        let ams:Int,tray:Int
        let material:String,color:String
        let extruder:Int?
        var id:String {"\(ams):\(tray)"}
        var title:String {"AMS \(ams+1) · Fach \(tray+1)"}
    }
    private(set) var raw:[String:Any]=[:]
    private(set) var receivedAt:Date?
    private(set) var inventoryAt:Date?
    private(set) var nozzleInventoryAt:Date?
    var state:String? {(raw["gcode_state"] as? String ?? raw["print_status"] as? String)?.uppercased()}
    var progress:Int? {number(raw["mc_percent"]).map {max(0,min(100,Int($0)))}}
    var remainingMinutes:Int? {number(raw["mc_remaining_time"]).map(Int.init)}
    var nozzleTemperature:Double? {number(raw["nozzle_temper"])}
    var bedTemperature:Double? {number(raw["bed_temper"])}
    var job:String? {raw["subtask_name"] as? String ?? raw["gcode_file"] as? String}
    func inventoryIsFresh(now:Date=Date())->Bool {inventoryAt.map {now.timeIntervalSince($0)>=0 && now.timeIntervalSince($0)<60} ?? false}
    private func number(_ value:Any?)->Double? {
        let n=(value as? NSNumber)?.doubleValue ?? (value as? String).flatMap(Double.init)
        return n?.isFinite == true ? n:nil
    }
    var slots:[Slot] {
        let ams=raw["ams"] as? [String:Any] ?? [:],units=ams["ams"] as? [[String:Any]] ?? []
        return units.flatMap {unit ->[Slot] in
            guard let id=number(unit["id"]),id.rounded()==id,(0...254).contains(id) else {return []}
            let info=(unit["info"] as? String).flatMap {UInt32($0,radix:16)},bound=info.map {Int(($0>>8)&15)}
            return (unit["tray"] as? [[String:Any]] ?? []).compactMap {tray in
                guard let slot=number(tray["id"]),slot.rounded()==slot,(0...3).contains(slot),
                      let material=tray["tray_type"] as? String,!material.isEmpty else {return nil}
                return Slot(ams:Int(id),tray:Int(slot),material:material,color:tray["tray_color"] as? String ?? "",extruder:bound.flatMap {[0,1].contains($0) ? $0:nil})
            }
        }
    }
    /// Studio sends object deltas; arrays replace rather than merge by index.
    /// Unrelated temperature reports must not refresh old AMS/nozzle evidence.
    mutating func merge(_ incoming:[String:Any],now:Date=Date()) {
        let oldAMS=raw["ams"] as? [String:Any] ?? [:]
        let diff=(incoming["command"] as? String)=="push_status" && (incoming["msg"] as? Int)==1
        func restore(_ previous:[String:Any],_ delta:[String:Any])->[String:Any] {
            var result=previous
            for (key,value) in delta {
                if let object=value as? [String:Any],let base=previous[key] as? [String:Any] {result[key]=restore(base,object)} else {result[key]=value}
            }
            return result
        }
        var merged=raw.merging(incoming) {_,new in new}
        if let device=incoming["device"] as? [String:Any] {
            merged["device"]=(raw["device"] as? [String:Any] ?? [:]).merging(device) {_,new in new}
            if let nozzle=device["nozzle"] {
                let object=nozzle as? [String:Any],info=object?["info"] as? [[String:Any]]
                let complete=object?["exist"] is Int && info != nil && info!.allSatisfy {$0["id"] is Int && number($0["diameter"]) != nil && $0["type"] is String && $0["stat"] is Int}
                nozzleInventoryAt=complete ? now:nil
            }
        } else if incoming["device"] != nil {nozzleInventoryAt=nil}
        let delta=incoming["ams"] as? [String:Any]
        func topologyChanged(_ base:[String:Any],_ delta:[String:Any])->Bool {
            ["ams_exist_bits","tray_exist_bits"].contains {key in
                guard let value=delta[key] else {return false};return String(describing:base[key] ?? "") != String(describing:value)
            }
        }
        let changed=topologyChanged(raw,incoming) || topologyChanged(oldAMS,delta ?? [:])
        if changed {inventoryAt=nil}
        if let delta {
            if diff {merged["ams"]=restore(oldAMS,delta)}
            if let units=delta["ams"] as? [[String:Any]],units.allSatisfy({$0["tray"] is [[String:Any]]}) {inventoryAt=now}
            else if diff,let units=(merged["ams"] as? [String:Any])?["ams"] as? [[String:Any]],units.allSatisfy({$0["tray"] is [[String:Any]]}) {} // Preserve original age.
            else {
                let keys=Set(["version","tray_now","tray_pre","tray_tar","cali_stat","cali_id"])
                let sameVersion=delta["version"] != nil && String(describing:delta["version"]!)==String(describing:oldAMS["version"] ?? "")
                if sameVersion,Set(delta.keys).isSubset(of:keys),let units=oldAMS["ams"] as? [[String:Any]],units.allSatisfy({$0["tray"] is [[String:Any]]}) {
                    merged["ams"]=oldAMS.merging(delta) {_,new in new}
                } else {inventoryAt=nil}
            }
        } else if incoming["ams"] != nil {inventoryAt=nil}
        raw=merged;receivedAt=now
    }
}

/// Runs on one queue; only sanitized status and errors cross into the UI.
final class BambuTelemetryConnection:@unchecked Sendable {
    private let queue=DispatchQueue(label:"info.schreiber.stlviewer.bambu-status")
    private let connection:NWConnection
    private let serial:String,user:String,token:String
    private let update:@Sendable (Result<BambuPrinterStatus,Error>)->Void
    private var decoder=BambuMQTT.Decoder(),status=BambuPrinterStatus()
    private var timer:DispatchSourceTimer?
    private var subscribed=false,closed=false
    private var lastPacket=Date()
    init(credentials:BambuSession,userID:String,serial:String,update:@escaping @Sendable (Result<BambuPrinterStatus,Error>)->Void) {
        self.serial=serial;user=userID;token=credentials.token;self.update=update
        let host=credentials.region == .china ? "cn.mqtt.bambulab.com":"us.mqtt.bambulab.com"
        connection=NWConnection(host:NWEndpoint.Host(host),port:8883,using:.tls)
    }
    func start() {queue.async {self.begin()}}
    func stop() {queue.async {self.finish(nil)}}
    private func begin() {
        guard !closed else {return}
        guard [serial,user].allSatisfy({!$0.isEmpty && $0.count<=128 && $0.utf8.allSatisfy({(48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0==45 || $0==95})}) else {finish(BambuTelemetryError.invalidPacket);return}
        lastPacket=Date()
        connection.stateUpdateHandler={[weak self] state in
            guard let self,!self.closed else {return}
            switch state {
            case .ready:
                do {self.send(try BambuMQTT.connect(client:"stlviewer-"+UUID().uuidString,user:"u_"+self.user,token:self.token));self.receive()} catch {self.finish(error)}
            case .failed: self.finish(BambuTelemetryError.disconnected)
            case .cancelled: self.finish(nil)
            default:break
            }
        }
        let timer=DispatchSource.makeTimerSource(queue:queue);self.timer=timer
        timer.schedule(deadline:.now()+10,repeating:10)
        timer.setEventHandler {[weak self] in
            guard let self,!self.closed else {return}
            if Date().timeIntervalSince(self.lastPacket) > (self.subscribed ? 90:30) {self.finish(BambuTelemetryError.timeout)}
            else if self.subscribed {self.send(Data([0xc0,0]))}
        }
        timer.resume();connection.start(queue:queue)
    }
    private func send(_ bytes:Data) {
        guard !closed else {return}
        connection.send(content:bytes,completion:.contentProcessed {[weak self] error in if error != nil {self?.finish(BambuTelemetryError.disconnected)}})
    }
    private func receive() {
        connection.receive(minimumIncompleteLength:1,maximumLength:64*1024) {[weak self] data,_,complete,error in
            guard let self,!self.closed else {return}
            do {
                if let data {for packet in try self.decoder.append(data) {try self.handle(packet)}}
                if complete || error != nil {self.finish(BambuTelemetryError.disconnected)} else {self.receive()}
            } catch {self.finish(error)}
        }
    }
    private func handle(_ packet:BambuMQTT.Packet) throws {
        lastPacket=Date()
        switch packet.header>>4 {
        case 2:
            guard packet.header==0x20,packet.payload.count==2,packet.payload[1]==0 else {throw BambuTelemetryError.rejected(packet.payload.count>=2 ? Int(packet.payload[1]):-1)}
            guard !subscribed else {throw BambuTelemetryError.invalidPacket}
            send(try BambuMQTT.subscribe(id:1,topic:"device/\(serial)/report"))
        case 9:
            guard packet.payload==Data([0,1,0]) else {throw BambuTelemetryError.invalidPacket}
            subscribed=true;send(try BambuMQTT.statusRequest(serial:serial))
        case 3:
            guard subscribed else {throw BambuTelemetryError.invalidPacket}
            let publication=try BambuMQTT.publication(packet)
            if let ack=publication.ack {send(ack)}
            guard publication.topic=="device/\(serial)/report" else {return}
            guard let body=try JSONSerialization.jsonObject(with:publication.body) as? [String:Any],
                  let print=(body["print"] ?? body["pushing"]) as? [String:Any] else {return}
            status.merge(print);update(.success(status))
        case 13:guard packet.payload.isEmpty else {throw BambuTelemetryError.invalidPacket}
        default:throw BambuTelemetryError.invalidPacket
        }
    }
    private func finish(_ error:Error?) {
        guard !closed else {return};closed=true;timer?.cancel();timer=nil
        connection.stateUpdateHandler=nil;connection.cancel()
        if let error {update(.failure(error))}
    }
    deinit {timer?.cancel();connection.cancel()}
}

@MainActor final class BambuLivePrinter:ObservableObject {
    @Published private(set) var status:BambuPrinterStatus?
    @Published private(set) var error:String?
    private var connection:BambuTelemetryConnection?
    private var generation=UUID()
    func start(credentials:BambuSession,userID:String,printer:BambuPrinter) {
        stop();let id=UUID();generation=id;status=nil;error=nil
        let connection=BambuTelemetryConnection(credentials:credentials,userID:userID,serial:printer.id) {[weak self] result in
            Task {@MainActor in
                guard let self,self.generation==id else {return}
                switch result {case .success(let status):self.status=status;self.error=nil;case .failure(let error):self.status=nil;self.error=error.localizedDescription}
            }
        }
        self.connection=connection;connection.start()
    }
    func stop() {generation=UUID();connection?.stop();connection=nil;status=nil}
    deinit {connection?.stop()}
}
