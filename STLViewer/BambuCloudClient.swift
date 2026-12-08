import Combine
import Foundation
import Security

enum BambuRegion:String,Codable,CaseIterable {case global,china
    var host:String {self == .china ? "https://api.bambulab.cn":"https://api.bambulab.com"}
    var title:String {self == .china ? "China":"Global / Europa"}
}
struct BambuSession:Codable {let account:String;let token:String;let region:BambuRegion}
struct BambuPrinter:Identifiable,Equatable {let id:String,name:String,model:String;let online:Bool}
enum BambuLogin {case session(BambuSession),verification}
enum BambuCloudError:LocalizedError {
    case rejected(Int),invalidResponse,expired,keychain
    var errorDescription:String? {switch self {
    case .rejected(let status):return "Bambu hat die Anfrage abgelehnt (HTTP \(status)). Bitte Anmeldung und Kontoregion prüfen."
    case .invalidResponse:return "Die Antwort von Bambu konnte nicht verarbeitet werden."
    case .expired:return "Die Bambu-Anmeldung ist abgelaufen. Bitte erneut anmelden."
    case .keychain:return "Die Bambu-Anmeldung konnte nicht sicher im Schlüsselbund gespeichert werden."
    }}
}
actor BambuCloudAPI {
    private let session:URLSession
    init(session:URLSession?=nil) {let configuration=URLSessionConfiguration.ephemeral;configuration.urlCache=nil;configuration.httpCookieStorage=nil;configuration.timeoutIntervalForRequest=30;self.session=session ?? URLSession(configuration:configuration)}
    private func request(_ path:String,region:BambuRegion,token:String?=nil,body:[String:String]?=nil) async throws ->[String:Any] {
        var request=URLRequest(url:URL(string:region.host+path)!);request.setValue("application/json",forHTTPHeaderField:"Accept")
        if let token {request.setValue("Bearer "+token,forHTTPHeaderField:"Authorization")}
        if let body {request.httpMethod="POST";request.httpBody=try JSONEncoder().encode(body);request.setValue("application/json",forHTTPHeaderField:"Content-Type")}
        let (data,response)=try await session.data(for:request)
        guard let response=response as? HTTPURLResponse else {throw BambuCloudError.invalidResponse}
        if response.statusCode==401,token != nil {throw BambuCloudError.expired}
        guard (200..<300).contains(response.statusCode) else {throw BambuCloudError.rejected(response.statusCode)}
        guard let result=try JSONSerialization.jsonObject(with:data) as? [String:Any] else {throw BambuCloudError.invalidResponse}
        return result
    }
    func login(account:String,password:String?=nil,code:String?=nil,region:BambuRegion) async throws ->BambuLogin {
        var body=["account":account]
        if let code {body["code"]=code} else if let password {body["password"]=password;body["apiError"]=""}
        let result=try await request("/v1/user-service/user/login",region:region,body:body)
        let nested=result["data"] as? [String:Any] ?? [:]
        if let token=(result["accessToken"] ?? nested["accessToken"]) as? String,!token.isEmpty {return .session(BambuSession(account:account,token:token,region:region))}
        if ["verifyCode","tfa"].contains(result["loginType"] as? String ?? "") {return .verification}
        throw BambuCloudError.invalidResponse
    }
    func sendCode(account:String,region:BambuRegion) async throws {
        let result=try await request("/v1/user-service/user/sendemail/code",region:region,body:["email":account,"type":"codeLogin"])
        guard result["success"] as? Bool != false,(result["code"] as? Int ?? 0)==0 else {throw BambuCloudError.invalidResponse}
    }
    func printers(_ credentials:BambuSession) async throws ->[BambuPrinter] {
        let result=try await request("/v1/iot-service/api/user/bind",region:credentials.region,token:credentials.token)
        let nested=result["data"] as? [String:Any] ?? [:]
        guard let devices=(result["devices"] ?? nested["devices"] ?? result["data"]) as? [[String:Any]] else {throw BambuCloudError.invalidResponse}
        return devices.compactMap {device in
            guard let id=(device["dev_id"] ?? device["device_id"] ?? device["sn"]) as? String,!id.isEmpty,id.count<=128,
                  id.utf8.allSatisfy({(48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0==45 || $0==95}) else {return nil}
            let name=(device["name"] ?? device["device_name"]) as? String ?? "Bambu-Drucker"
            let model=(device["dev_product_name"] ?? device["dev_model_name"] ?? device["model"]) as? String ?? "Bambu Lab"
            let online=(device["online"] as? Bool)==true || String(describing:device["online"] ?? "")=="1"
            return BambuPrinter(id:id,name:name,model:model,online:online)
        }.sorted {$0.name.localizedStandardCompare($1.name) == .orderedAscending}
    }
    func userID(_ credentials:BambuSession) async throws ->String {
        func identifier(_ raw:Any?)->String? {
            var id=(raw as? String) ?? (raw as? NSNumber)?.stringValue ?? ""
            if id.hasPrefix("u_") {id=String(id.dropFirst(2))}
            return !id.isEmpty && id.count<=128 && id.utf8.allSatisfy({(48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0==45 || $0==95}) ? id:nil
        }
        // The store has already validated this token through /user/bind.
        // Claims select the MQTT username, never grant authorization locally;
        // the broker independently authenticates the same bearer token.
        let parts=credentials.token.split(separator:".",omittingEmptySubsequences:false)
        if parts.count==3,parts[1].count<=16384 {
            var encoded=String(parts[1]).replacingOccurrences(of:"-",with:"+").replacingOccurrences(of:"_",with:"/")
            encoded+=String(repeating:"=",count:(4-encoded.count%4)%4)
            if let bytes=Data(base64Encoded:encoded),let claims=(try? JSONSerialization.jsonObject(with:bytes)) as? [String:Any],
               let id=identifier(claims["user_id"] ?? claims["uid"] ?? claims["sub"]) {return id}
        }
        let result=try await request("/v1/design-user-service/my/preference",region:credentials.region,token:credentials.token)
        let nested=result["data"] as? [String:Any] ?? [:]
        let raw=result["uid"] ?? result["user_id"] ?? nested["uid"] ?? nested["user_id"]
        guard let id=identifier(raw) else {throw BambuCloudError.invalidResponse}
        return id
    }
}
protocol BambuCredentialStorage {func load() throws ->BambuSession?;func save(_ session:BambuSession) throws;func clear() throws}
struct BambuKeychain:BambuCredentialStorage {
    private var query:[String:Any] {[kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:"info.schreiber.stlviewer.bambu",kSecAttrAccount as String:"cloud-session"]}
    func load() throws ->BambuSession? {
        var q=query;q[kSecReturnData as String]=true;q[kSecMatchLimit as String]=kSecMatchLimitOne
        var item:CFTypeRef?;let status=SecItemCopyMatching(q as CFDictionary,&item)
        if status==errSecItemNotFound {return nil};guard status==errSecSuccess,let data=item as? Data else {throw BambuCloudError.keychain}
        return try JSONDecoder().decode(BambuSession.self,from:data)
    }
    func save(_ session:BambuSession) throws {
        let attributes:[String:Any]=[kSecValueData as String:try JSONEncoder().encode(session),kSecAttrAccessible as String:kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        var status=SecItemUpdate(query as CFDictionary,attributes as CFDictionary)
        if status==errSecItemNotFound {status=SecItemAdd(query.merging(attributes){_,new in new} as CFDictionary,nil)}
        guard status==errSecSuccess else {throw BambuCloudError.keychain}
    }
    func clear() throws {let status=SecItemDelete(query as CFDictionary);guard [errSecSuccess,errSecItemNotFound].contains(status) else {throw BambuCloudError.keychain}}
}
@MainActor final class BambuCloudStore:ObservableObject {
    @Published private(set) var credentials:BambuSession?
    @Published private(set) var printers:[BambuPrinter]=[]
    @Published private(set) var userID:String?
    @Published private(set) var busy=false
    @Published var verification=false
    @Published var error:String?
    private let api:BambuCloudAPI
    private let storage:any BambuCredentialStorage
    private var generation=UUID()
    init(api:BambuCloudAPI=BambuCloudAPI(),storage:any BambuCredentialStorage=BambuKeychain()) {self.api=api;self.storage=storage;do {credentials=try storage.load()} catch {self.error=error.localizedDescription}}
    func login(account:String,password:String,code:String,region:BambuRegion) async {
        guard !busy else {return};let generation=self.generation;busy=true;error=nil;defer {busy=false}
        do {
            let result=try await api.login(account:account.trimmingCharacters(in:.whitespacesAndNewlines),password:verification ? nil:password,code:verification ? code:nil,region:region)
            guard generation==self.generation else {return}
            switch result {
            case .verification:try await api.sendCode(account:account,region:region);guard generation==self.generation else {return};verification=true
            case .session(let session):
                let devices=try await api.printers(session)
                guard generation==self.generation else {return}
                let user=try await api.userID(session)
                guard generation==self.generation else {return}
                try storage.save(session);credentials=session;printers=devices;userID=user;verification=false
            }
        }catch {if generation==self.generation {self.error=error.localizedDescription}}
    }
    func sendCode(account:String,region:BambuRegion) async {
        guard !busy else {return};let generation=self.generation;busy=true;error=nil;defer {busy=false}
        do {try await api.sendCode(account:account.trimmingCharacters(in:.whitespacesAndNewlines),region:region);if generation==self.generation {verification=true}} catch {if generation==self.generation {self.error=error.localizedDescription}}
    }
    func refresh() async {
        guard !busy,let credentials else {return};let generation=self.generation;busy=true;error=nil;defer {busy=false}
        do {
            let devices=try await api.printers(credentials)
            guard generation==self.generation else {return}
            let user=try await api.userID(credentials)
            guard generation==self.generation else {return};printers=devices;userID=user
        }catch BambuCloudError.expired {
            guard generation==self.generation else {return};printers=[];userID=nil;self.credentials=nil;try? storage.clear();error=BambuCloudError.expired.localizedDescription
        }catch {if generation==self.generation {printers=[];userID=nil;self.error=error.localizedDescription}}
    }
    func disconnect() {generation=UUID();do {try storage.clear();credentials=nil;printers=[];userID=nil;verification=false;error=nil}catch {self.error=error.localizedDescription}}
    func owns(_ session:BambuSession,userID:String?)->Bool {
        guard let active=credentials,let userID else {return false}
        return active.token==session.token && active.region==session.region && self.userID==userID
    }
}
