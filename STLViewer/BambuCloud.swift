import SwiftUI

struct BambuCloudView:View {
    private enum InputField:Hashable {case account,password,code}
    @EnvironmentObject private var store:BambuCloudStore
    @FocusState private var focused:InputField?
    @State private var account=""
    @State private var password=""
    @State private var code=""
    @State private var region=BambuRegion.global
    var body:some View {
        Form {
            Section {Text("Verbinde dein Bambu-Konto, um die zugehörigen Drucker direkt von Bambu abzurufen. Slicing bleibt auf dem Gerät. Zugangsdaten gehen ausschließlich an Bambu; die Anmeldung wird im iOS-Schlüsselbund geschützt. Lokale Verbindungsdateien bleiben geschützt auf diesem Gerät.").font(.subheadline)}
            if let credentials=store.credentials {
                Section("Konto") {Text(credentials.account);Text(credentials.region.title).foregroundStyle(.secondary);Button("Drucker aktualisieren") {Task {await store.refresh()}};Button("Abmelden",role:.destructive) {store.disconnect()}}
                Section("Meine Drucker") {
                    if store.printers.isEmpty {Text("Keine gebundenen Drucker gefunden.")}
                    ForEach(store.printers) {printer in NavigationLink {BambuPrinterDetailView(credentials:credentials,userID:store.userID,printer:printer)} label:{VStack(alignment:.leading) {Text(printer.name);Text(printer.model+" · "+(printer.online ? "Online":"Offline")).font(.caption).foregroundStyle(.secondary)}}}
                }
            } else {
                Section("Anmeldung") {
                    Picker("Kontoregion",selection:$region) {ForEach(BambuRegion.allCases,id:\.self) {Text($0.title).tag($0)}}
                    TextField("Bambu-E-Mail",text:$account).textContentType(.username).keyboardType(.emailAddress).autocorrectionDisabled().textInputAutocapitalization(.never).focused($focused,equals:.account)
                    if store.verification {TextField("Bestätigungscode aus der E-Mail",text:$code).textContentType(.oneTimeCode).keyboardType(.numberPad).focused($focused,equals:.code);Text("Den sechsstelligen E-Mail-Code eingeben. Ein Authenticator-Code ist hier nicht erforderlich.").font(.caption).foregroundStyle(.secondary)}
                    else {SecureField("Bambu-Passwort",text:$password).textContentType(.password).focused($focused,equals:.password)}
                    Button(store.verification ? "Code bestätigen":"Verbinden") {Task {await store.login(account:account,password:password,code:code,region:region);password=""}}.disabled(account.isEmpty || (store.verification ? code.count != 6:password.isEmpty))
                    Button(store.verification ? "Neuen E-Mail-Code anfordern":"E-Mail-Code anfordern") {Task {await store.sendCode(account:account,region:region)}}.disabled(!account.contains("@"))
                    if !store.verification {
                        Button("Vorhandenen Code eingeben") {focused=nil;store.useExistingCode()}.disabled(!account.contains("@"))
                    }
                }.disabled(store.busy)
            }
            if store.busy {ProgressView("Bambu-Anfrage läuft …")}
            if let error=store.error {Section {Text(error).foregroundStyle(.orange)}}
        }.navigationTitle("Bambu-Konto & Drucker").task {await store.refresh()}
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.interactively)
        .toolbar {ToolbarItemGroup(placement:.keyboard) {Spacer();Button("Fertig") {focused=nil}.accessibilityIdentifier("dismissBambuKeyboard")}}
        .onChange(of:region) {_,_ in store.verification=false;code=""}
        .onChange(of:account) {_,_ in store.verification=false;code=""}
    }
}
struct AppSettingsView:View {
    @Environment(\.dismiss) private var dismiss
    var body:some View {NavigationStack {List {Section("Slicing") {NavigationLink {SlicerSettingsView()} label:{Label("Slicer-Einstellungen",systemImage:"slider.horizontal.3")}};Section("Drucker") {NavigationLink {BambuCloudView()} label:{Label("Bambu-Konto & Drucker",systemImage:"printer")}};Section {NavigationLink("Lizenzen und Quellcode") {SlicingLicenseView()}}}.navigationTitle("Einstellungen").toolbar {ToolbarItem(placement:.confirmationAction) {Button("Fertig") {dismiss()}}}}.preferredColorScheme(.dark).tint(.mint)}
}
