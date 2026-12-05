import SwiftUI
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
            guard let id=(device["dev_id"] ?? device["device_id"] ?? device["sn"]) as? String,!id.isEmpty else {return nil}
            let name=(device["name"] ?? device["device_name"]) as? String ?? "Bambu-Drucker"
            let model=(device["dev_product_name"] ?? device["dev_model_name"] ?? device["model"]) as? String ?? "Bambu Lab"
            let online=(device["online"] as? Bool)==true || String(describing:device["online"] ?? "")=="1"
            return BambuPrinter(id:id,name:name,model:model,online:online)
        }.sorted {$0.name.localizedStandardCompare($1.name) == .orderedAscending}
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
    @Published private(set) var busy=false
    @Published var verification=false
    @Published var error:String?
    private let api:BambuCloudAPI
    private let storage:any BambuCredentialStorage
    init(api:BambuCloudAPI=BambuCloudAPI(),storage:any BambuCredentialStorage=BambuKeychain()) {self.api=api;self.storage=storage;do {credentials=try storage.load()} catch {self.error=error.localizedDescription}}
    func login(account:String,password:String,code:String,region:BambuRegion) async {
        guard !busy else {return};busy=true;error=nil;defer {busy=false}
        do {
            let result=try await api.login(account:account.trimmingCharacters(in:.whitespacesAndNewlines),password:verification ? nil:password,code:verification ? code:nil,region:region)
            switch result {
            case .verification:try await api.sendCode(account:account,region:region);verification=true
            case .session(let session):let devices=try await api.printers(session);try storage.save(session);credentials=session;printers=devices;verification=false
            }
        }catch {self.error=error.localizedDescription}
    }
    func sendCode(account:String,region:BambuRegion) async {
        guard !busy else {return};busy=true;error=nil;defer {busy=false}
        do {try await api.sendCode(account:account.trimmingCharacters(in:.whitespacesAndNewlines),region:region);verification=true} catch {self.error=error.localizedDescription}
    }
    func refresh() async {
        guard !busy,let credentials else {return};busy=true;error=nil;defer {busy=false}
        do {printers=try await api.printers(credentials)}catch BambuCloudError.expired {printers=[];self.credentials=nil;try? storage.clear();error=BambuCloudError.expired.localizedDescription}catch {self.error=error.localizedDescription}
    }
    func disconnect() {do {try storage.clear();credentials=nil;printers=[];verification=false;error=nil}catch {self.error=error.localizedDescription}}
}
struct BambuCloudView:View {
    @StateObject private var store=BambuCloudStore()
    @State private var account=""
    @State private var password=""
    @State private var code=""
    @State private var region=BambuRegion.global
    var body:some View {
        Form {
            Section {Text("Verbinde dein Bambu-Konto, um die zugehörigen Drucker direkt von Bambu abzurufen. Slicing bleibt auf dem Gerät. Zugangsdaten gehen ausschließlich an Bambu; das Sitzungstoken bleibt im iOS-Schlüsselbund.").font(.subheadline)}
            if let credentials=store.credentials {
                Section("Konto") {Text(credentials.account);Text(credentials.region.title).foregroundStyle(.secondary);Button("Drucker aktualisieren") {Task {await store.refresh()}};Button("Abmelden",role:.destructive) {store.disconnect()}}
                Section("Meine Drucker") {
                    if store.printers.isEmpty {Text("Keine gebundenen Drucker gefunden.")}
                    ForEach(store.printers) {printer in NavigationLink {Form {LabeledContent("Drucker",value:printer.name);LabeledContent("Modell",value:printer.model);LabeledContent("Verbindung",value:printer.online ? "Online":"Offline");Section("Druckversand") {Text("Direkter Cloud-Druck ist noch nicht verfügbar. Dafür fehlt die von Bambu akzeptierte mobile App-Identität. Es wird kein Druckauftrag gesendet. Den lokal erzeugten G-Code kannst du im Viewer exportieren.")}}.navigationTitle(printer.name)} label:{VStack(alignment:.leading) {Text(printer.name);Text(printer.model+" · "+(printer.online ? "Online":"Offline")).font(.caption).foregroundStyle(.secondary)}}}
                }
            } else {
                Section("Anmeldung") {
                    Picker("Kontoregion",selection:$region) {ForEach(BambuRegion.allCases,id:\.self) {Text($0.title).tag($0)}}
                    TextField("Bambu-E-Mail",text:$account).textContentType(.username).keyboardType(.emailAddress).autocorrectionDisabled().textInputAutocapitalization(.never)
                    if store.verification {TextField("Bestätigungscode aus der E-Mail",text:$code).textContentType(.oneTimeCode).keyboardType(.numberPad);Text("Den sechsstelligen E-Mail-Code eingeben. Ein Authenticator-Code ist hier nicht erforderlich.").font(.caption).foregroundStyle(.secondary)}
                    else {SecureField("Bambu-Passwort",text:$password).textContentType(.password)}
                    Button(store.verification ? "Code bestätigen":"Verbinden") {Task {await store.login(account:account,password:password,code:code,region:region);password=""}}.disabled(account.isEmpty || (store.verification ? code.count != 6:password.isEmpty))
                    Button("E-Mail-Code anfordern") {Task {await store.sendCode(account:account,region:region)}}.disabled(!account.contains("@"))
                }.disabled(store.busy)
            }
            if store.busy {ProgressView("Bambu-Anfrage läuft …")}
            if let error=store.error {Section {Text(error).foregroundStyle(.orange)}}
        }.navigationTitle("Bambu-Konto & Drucker").task {await store.refresh()}
        .onChange(of:region) {_,_ in store.verification=false;code=""}
        .onChange(of:account) {_,_ in store.verification=false;code=""}
    }
}
struct AppSettingsView:View {
    @Environment(\.dismiss) private var dismiss
    var body:some View {NavigationStack {List {Section("Slicing") {NavigationLink {SlicerSettingsView()} label:{Label("Slicer-Einstellungen",systemImage:"slider.horizontal.3")}};Section("Drucker") {NavigationLink {BambuCloudView()} label:{Label("Bambu-Konto & Drucker",systemImage:"printer")}};Section {NavigationLink("Lizenzen und Quellcode") {SlicingLicenseView()}}}.navigationTitle("Einstellungen").toolbar {ToolbarItem(placement:.confirmationAction) {Button("Fertig") {dismiss()}}}}.preferredColorScheme(.dark).tint(.mint)}
}
