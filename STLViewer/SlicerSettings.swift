import SwiftUI

@MainActor final class SlicerPreferences:ObservableObject {
    @Published var overrides:[String:String] {didSet {if let data=try? JSONEncoder().encode(overrides) {UserDefaults.standard.set(data,forKey:"slicer.overrides")}}}
    @Published var profile:String {didSet {UserDefaults.standard.set(profile,forKey:"slicer.profile")}}
    @Published var printerID:String {didSet {UserDefaults.standard.set(printerID,forKey:"slicer.printer")}}
    init() {
        overrides=(UserDefaults.standard.data(forKey:"slicer.overrides").flatMap {try? JSONDecoder().decode([String:String].self,from:$0)}) ?? [:]
        profile=UserDefaults.standard.string(forKey:"slicer.profile") ?? ""
        printerID=UserDefaults.standard.string(forKey:"slicer.printer") ?? ""
    }
}
struct SlicerOption:Decodable,Identifiable {
    let key:String,label:String,category:String,help:String,unit:String,value:String
    let type:Int,editable:Bool,choices:[String],choiceLabels:[String],minimum:Double,maximum:Double,multiline:Bool
    var id:String {key}
    var title:String {SlicerLanguage.text(label.isEmpty ? key:label)}
    var group:String {SlicerLanguage.text(category.isEmpty ? "Weitere Einstellungen":category)}
}
enum SlicerLanguage {
    static let strings:[String:String] = {
        guard let url=Bundle.main.url(forResource:"de",withExtension:"json",subdirectory:"SlicingProfiles"),let data=try? Data(contentsOf:url),let strings=try? JSONDecoder().decode([String:String].self,from:data) else {return [:]};return strings
    }()
    static func text(_ text:String)->String {strings[text] ?? text}
}
enum SlicerConfiguration {
    static func load(source:URL?,profile:String,plate:Int) async throws ->[SlicerOption] {
        let profilePath=profile.isEmpty ? "":Bundle.main.url(forResource:profile,withExtension:"json",subdirectory:"SlicingProfiles")?.path
        guard let profilePath else {throw ViewerError.invalid("Das Druckprofil fehlt.")}
        return try await Task.detached(priority:.userInitiated) {
            guard let job=sv_slice_create() else {throw ViewerError.invalid("Der Slicer konnte nicht gestartet werden.")}
            defer {sv_slice_destroy(job)}
            let directory=FileManager.default.temporaryDirectory.appendingPathComponent("STLViewer-Settings-"+UUID().uuidString)
            try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
            defer {try? FileManager.default.removeItem(at:directory)}
            guard sv_slice_configuration(job,source?.path ?? "",profilePath,Int32(plate),directory.path)==0 else {throw ViewerError.invalid(String(cString:sv_slice_error(job)))}
            return try JSONDecoder().decode([SlicerOption].self,from:Data(String(cString:sv_slice_result(job)).utf8))
        }.value
    }
}
struct SlicerSettingsView:View {
    var source:URL?=nil
    var initialProfile:String?=nil
    var plate:Int=0
    @EnvironmentObject private var preferences:SlicerPreferences
    @State private var options:[SlicerOption]=[]
    @State private var profiles:[SliceProfile]=[]
    @State private var selectedProfile=""
    @State private var search=""
    @FocusState private var searchFocused:Bool
    @State private var onlyChanged=false
    @State private var loading=true
    @State private var error:String?
    @State private var initialized=false
    private var filtered:[SlicerOption] {options.filter {(!onlyChanged || preferences.overrides[$0.key] != nil) && (search.isEmpty || [$0.title,$0.key,$0.group].contains(where:{$0.localizedCaseInsensitiveContains(search)}))}}
    var body:some View {
        List {
            Section {HStack {Image(systemName:"magnifyingglass").foregroundStyle(.secondary);TextField("Name oder Parameter suchen",text:$search).autocorrectionDisabled().textInputAutocapitalization(.never).focused($searchFocused).accessibilityIdentifier("slicerSearch")}}
            Section {
                Text("Eigene Werte überschreiben beim Slicen das gewählte Druckprofil. Ohne eigene Werte bleiben die Einstellungen des Projekts oder Standardprofils erhalten.").font(.subheadline)
                Picker("Referenzprofil",selection:$selectedProfile) {
                    Text(source == nil ? "Bambu-Standardwerte":"Aus dem Projekt").tag("")
                    ForEach(profiles) {Text($0.name).tag($0.id)}
                }
                if source == nil {Button("Als Standard für STL/OBJ verwenden") {preferences.profile=selectedProfile}.disabled(selectedProfile.isEmpty)}
                Toggle("Nur eigene Änderungen",isOn:$onlyChanged)
                Text("\(options.count) Parameter · \(preferences.overrides.count) eigene Werte").font(.caption).foregroundStyle(.secondary)
            }
            if loading {ProgressView("Slicer-Einstellungen lesen …")}
            if let error {Text(error).foregroundStyle(.orange)}
            ForEach(Array(Set(filtered.map(\.group))).sorted(),id:\.self) {group in
                Section(group) {
                    ForEach(filtered.filter {$0.group==group}) {option in
                        NavigationLink {SlicerOptionEditor(option:option)} label:{VStack(alignment:.leading,spacing:4) {Text(option.title);Text(preferences.overrides[option.key] ?? option.value).font(.caption.monospaced()).foregroundStyle(preferences.overrides[option.key] == nil ? Color.secondary:Color.mint).lineLimit(2)}}.accessibilityIdentifier("slicerOption."+option.key).simultaneousGesture(TapGesture().onEnded {searchFocused=false})
                    }
                }
            }
        }
        .navigationTitle("Slicer-Einstellungen")
        .task {if !initialized {initialized=true;selectedProfile=initialProfile ?? preferences.profile;if let url=Bundle.main.url(forResource:"catalog",withExtension:"json",subdirectory:"SlicingProfiles"),let data=try? Data(contentsOf:url) {profiles=(try? JSONDecoder().decode([SliceProfile].self,from:data)) ?? []};await load()}}
        .onChange(of:selectedProfile) {_,_ in Task {await load()}}
    }
    private func load() async {
        loading=true;error=nil;let requested=selectedProfile
        do {let values=try await SlicerConfiguration.load(source:source,profile:requested,plate:plate);guard requested==selectedProfile else {return};options=values;loading=false}
        catch {guard requested==selectedProfile else {return};self.error=error.localizedDescription;loading=false}
    }
}
private struct SlicerOptionEditor:View {
    let option:SlicerOption
    @EnvironmentObject private var preferences:SlicerPreferences
    @Environment(\.dismiss) private var dismiss
    @State private var draft=""
    @State private var error:String?
    var body:some View {
        Form {
            Section {Text(option.title).font(.headline);if !option.help.isEmpty {Text(SlicerLanguage.text(option.help))};if !option.unit.isEmpty {Text("Einheit: \(option.unit)").foregroundStyle(.secondary)}}
            Section("Wert") {
                if option.type==8 {Toggle("Aktiviert",isOn:Binding(get:{draft=="1"},set:{draft=$0 ? "1":"0"}))}
                else if option.type==9 && !option.choices.isEmpty {Picker("Auswahl",selection:$draft) {ForEach(Array(option.choices.enumerated()),id:\.element) {index,value in Text(SlicerLanguage.text(index<option.choiceLabels.count ? option.choiceLabels[index]:value)).tag(value)}}}
                else {TextEditor(text:$draft).font(.body.monospaced()).frame(minHeight:option.multiline ? 220:90).autocorrectionDisabled().textInputAutocapitalization(.never).accessibilityIdentifier("slicerOptionValue")}
                if option.type>=0x4000 {Text("Bei Listen das Format des angezeigten Profilwerts beibehalten. Zahlen verwenden einen Dezimalpunkt.").font(.caption).foregroundStyle(.secondary)}
                Text("Profilwert: \(option.value)").font(.caption).foregroundStyle(.secondary)
            }.disabled(!option.editable)
            if let error {Text(error).foregroundStyle(.orange)}
            Section {
                Button("Eigenen Wert speichern") {save()}.disabled(!option.editable).accessibilityIdentifier("saveSlicerOption")
                Button("Profilwert übernehmen") {preferences.overrides.removeValue(forKey:option.key);dismiss()}
                if !option.editable {Text("Dieser Parameter ist schreibgeschützt oder auf iOS nicht verfügbar.").foregroundStyle(.secondary)}
            }
        }.navigationTitle(option.title).navigationBarTitleDisplayMode(.inline)
        .onAppear {draft=preferences.overrides[option.key] ?? option.value}
    }
    private func save() {
        // The native engine performs authoritative type/config validation again before slicing.
        if [1,2,4,5].contains(option.type) {
            let text=draft.trimmingCharacters(in:.whitespacesAndNewlines).replacingOccurrences(of:",",with:".")
            let percent=text.hasSuffix("%"),number=percent ? String(text.dropLast()):text
            guard let value=Double(number),value.isFinite,!(option.type==2 && value.rounded() != value),!(percent && [1,2].contains(option.type)),value>=option.minimum,value<=option.maximum else {error="Bitte einen gültigen Wert im zulässigen Bereich eingeben.";return}
            draft=option.type==2 ? String(format:"%.0f",value):text
        }
        preferences.overrides[option.key]=draft;dismiss()
    }
}
