import Foundation
import SwiftUI

struct SlicePlate:Decodable,Identifiable {let index:Int;let name:String;var id:Int {index}}
struct SliceProject:Decodable {
    let hasProfile:Bool
    let printer:String
    let nozzle:String
    let material:String
    let bedType:String
    let plates:[SlicePlate]
    let engine:String
}
struct SliceProfile:Decodable,Identifiable {let id:String;let name:String;let material:String;let process:String}

extension SliceProfile {
    struct Machine:Equatable {let name:String;let nozzles:[Double]}
    static func machine(for id:String) throws ->Machine {
        guard let url=Bundle.main.url(forResource:id,withExtension:"json",subdirectory:"SlicingProfiles"),
              let config=try JSONSerialization.jsonObject(with:Data(contentsOf:url)) as? [String:Any],
              let name=config["printer_model"] as? String,let values=config["nozzle_diameter"] as? [String],
              !values.isEmpty else {throw ViewerError.invalid("Das Druckerprofil ist unvollständig.")}
        let nozzles=values.compactMap(Double.init)
        guard nozzles.count==values.count else {throw ViewerError.invalid("Die Düsen im Druckerprofil sind ungültig.")}
        return Machine(name:BambuDispatchDescriptor.canonicalMachine(name),nozzles:nozzles)
    }
    static func preferred(for machine:String,profiles:[Self],previous:String)->String {
        let name=BambuDispatchDescriptor.canonicalMachine(machine)
        let matches=profiles.filter {(try? Self.machine(for:$0.id).name)==name}
        if matches.contains(where:{$0.id==previous}) {return previous}
        return matches.first(where:{(try? Self.machine(for:$0.id).nozzles.allSatisfy {$0==0.4})==true})?.id ?? matches.first?.id ?? ""
    }
}

/// The C++ worker and progress reader keep this owner alive until both have stopped.
private final class SliceOperation:@unchecked Sendable {
    let handle:OpaquePointer
    init() throws {
        guard let handle=sv_slice_create() else {throw ViewerError.invalid("Für den Slicer ist nicht genügend Arbeitsspeicher verfügbar.")}
        self.handle=handle
    }
    deinit {sv_slice_destroy(handle)}
    func cancel() {sv_slice_cancel(handle)}
    func result(_ code:Int32) throws ->Data {
        if code==2 {throw CancellationError()}
        guard code==0 else {throw ViewerError.invalid(String(cString:sv_slice_error(handle)))}
        return Data(String(cString:sv_slice_result(handle)).utf8)
    }
}

@MainActor final class LocalSlicer:ObservableObject {
    @Published var project:SliceProject?
    @Published var profiles:[SliceProfile]=[]
    @Published var progress:Float=0
    @Published var phase=0
    @Published var preparing=false
    @Published var running=false
    @Published var error:String?
    private(set) var printPackage:URL?
    private(set) var printConfiguration:URL?
    private var operation:SliceOperation?
    private var workingDirectory:URL?
    private var preparedSource:URL?
    private var inspectedSource:URL?
    var configurationSource:URL? {preparedSource}
    var phaseText:String {switch phase {case 0:return "Modell lesen";case 1:return "Druckprofil prüfen";case 2:return "Modell lokal slicen";case 3:return "Geslicte Dateien schreiben";default:return "Abgeschlossen"}}
    deinit {if let directory=workingDirectory {try? FileManager.default.removeItem(at:directory)}}
    func cancel() {operation?.cancel()}
    func cleanup() {
        guard !running,!preparing else {cancel();return}
        if let directory=workingDirectory {try? FileManager.default.removeItem(at:directory);workingDirectory=nil}
    }
    private func directory() throws ->URL {
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent("STLViewer-Slicing-"+UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        workingDirectory=folder;return folder
    }
    func inspect(_ source:URL) async {
        preparing=true;error=nil;project=nil;preparedSource=nil;inspectedSource=nil
        defer {preparing=false;operation=nil}
        do {
            if let catalog=Bundle.main.url(forResource:"catalog",withExtension:"json",subdirectory:"SlicingProfiles") {
                profiles=try JSONDecoder().decode([SliceProfile].self,from:Data(contentsOf:catalog))
            }
            let op=try SliceOperation();operation=op
            let folder=try directory()
            let prepared=try await withTaskCancellationHandler {
                try await Task.detached(priority:.userInitiated) {
                    let input=try SlicingMesh.prepare(source,in:folder)
                    return (try op.result(sv_slice_inspect(op.handle,input.path,folder.path)),input)
                }.value
            } onCancel:{op.cancel()}
            project=try JSONDecoder().decode(SliceProject.self,from:prepared.0)
            preparedSource=prepared.1;inspectedSource=source
        } catch is CancellationError {} catch {self.error=error.localizedDescription}
    }
    func slice(_ source:URL,profile:String,plate:Int,bedType:String="",overrides:[String:String]=[:]) async throws ->URL {
        guard !running,!preparing else {throw ViewerError.invalid("Der Slicer ist bereits beschäftigt.")}
        guard let input=preparedSource,inspectedSource==source else {throw ViewerError.invalid("Bitte das Modell zuerst im Slicing-Fenster laden.")}
        running=true;error=nil;progress=0;phase=0;printPackage=nil;printConfiguration=nil
        defer {running=false;operation=nil}
        let op=try SliceOperation();operation=op
        let folder=try workingDirectory ?? directory()
        let output=folder.appendingPathComponent(source.deletingPathExtension().lastPathComponent+"-Platte-\(plate+1).gcode")
        let selectedBed=bedType.isEmpty && !profile.isEmpty && project?.hasProfile != true ? "Textured PEI Plate":bedType
        let profilePath:String
        if profile.isEmpty {profilePath=""}
        else {
            guard let url=Bundle.main.url(forResource:profile,withExtension:"json",subdirectory:"SlicingProfiles") else {throw ViewerError.invalid("Das Druckprofil fehlt in der App.")}
            profilePath=url.path
        }
        let encoded=String(decoding:try JSONEncoder().encode(overrides),as:UTF8.self)
        let monitor=Task {
            while !Task.isCancelled {
                progress=sv_slice_progress(op.handle);phase=Int(sv_slice_phase(op.handle))
                try? await Task.sleep(nanoseconds:200_000_000)
            }
        }
        defer {monitor.cancel()}
        let result = try await withTaskCancellationHandler {
            try await Task.detached(priority:.userInitiated) {
                try op.result(sv_slice_run(op.handle,input.path,profilePath,Int32(plate),output.path,folder.path,selectedBed,encoded))
            }.value
        } onCancel:{op.cancel()}
        struct NativeResult:Decodable {let package:String;let configuration:String}
        let native=try JSONDecoder().decode(NativeResult.self,from:result)
        if !profile.isEmpty {
            let expected=try SliceProfile.machine(for:profile)
            let actual=try BambuPrintPackage.read(URL(fileURLWithPath:native.package),expectedGCode:output)
            guard BambuDispatchDescriptor.canonicalMachine(actual.printer)==expected.name,
                  actual.nozzles.compactMap(Double.init)==expected.nozzles else {
                throw ViewerError.invalid("Eigene Slicer-Einstellungen widersprechen dem gewählten Druckerprofil. Bitte die eigenen Drucker- und Düsenwerte zurücksetzen und neu slicen.")
            }
        }
        printPackage=URL(fileURLWithPath:native.package);printConfiguration=URL(fileURLWithPath:native.configuration)
        progress=1;phase=4
        return output
    }
}

struct SlicingSheet:View {
    let source:URL
    var targetPrinter:BambuPrinter?=nil
    var initialPlate=0
    let finished:(URL,URL,URL,Int,String?) async throws ->Void
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var preferences:SlicerPreferences
    @EnvironmentObject private var cloud:BambuCloudStore
    @StateObject private var slicer=LocalSlicer()
    @State private var profile=""
    @State private var plate=0
    @State private var bedType=""
    @State private var importing=false
    @State private var selectedPrinterID=""
    private var selectedPrinter:BambuPrinter? {cloud.printers.first {$0.id==selectedPrinterID} ?? (targetPrinter?.id==selectedPrinterID ? targetPrinter:nil)}
    private var selectedMachine:String? {selectedPrinter.map {BambuDispatchDescriptor.canonicalMachine($0.model)}}
    private var activeModel:String {selectedMachine ?? ((try? SliceProfile.machine(for:profile).name) ?? (slicer.project?.hasProfile==true ? BambuDispatchDescriptor.canonicalMachine(slicer.project?.printer ?? ""):""))}
    private var availableModels:[String] {Array(Set(slicer.profiles.compactMap {try? SliceProfile.machine(for:$0.id).name})).sorted()}
    private var matchingProfiles:[SliceProfile] {guard !activeModel.isEmpty else {return slicer.profiles};return slicer.profiles.filter {(try? SliceProfile.machine(for:$0.id).name)==activeModel}}
    private var canUseProject:Bool {guard slicer.project?.hasProfile==true else {return false};guard let selectedMachine else {return true};return BambuDispatchDescriptor.canonicalMachine(slicer.project?.printer ?? "")==selectedMachine}
    private let accent=Color(red:0.3,green:0.94,blue:0.8)
    var body:some View {
        NavigationStack {
            Form {
                Section {Text(source.deletingPathExtension().lastPathComponent).font(.headline);Text("Slicing direkt auf diesem iPhone oder iPad. Das Modell wird dafür nicht hochgeladen.").font(.subheadline).foregroundStyle(.secondary)}
                if slicer.preparing {Section {ProgressView("Modell und Druckprofile werden gelesen …")}}
                if let project=slicer.project {
                    Section("Druckplatte") {Picker("Platte",selection:$plate) {ForEach(project.plates) {Text($0.name).tag($0.index)}}}.disabled(slicer.running || importing)
                    Section("Drucker und Material") {
                        Picker("Druckermodell",selection:Binding(get:{activeModel},set:{model in
                            if selectedMachine != model {selectedPrinterID=""}
                            profile=SliceProfile.preferred(for:model,profiles:slicer.profiles,previous:profile)
                        })) {
                            Text("Bitte auswählen").tag("")
                            ForEach(availableModels,id:\.self) {Text($0).tag($0)}
                        }.accessibilityIdentifier("sliceMachine")
                        if !cloud.printers.isEmpty {
                            Picker("Zieldrucker",selection:$selectedPrinterID) {
                                Text("Nur Druckprofil verwenden").tag("")
                                ForEach(cloud.printers.filter {printer in slicer.profiles.contains {(try? SliceProfile.machine(for:$0.id).name)==BambuDispatchDescriptor.canonicalMachine(printer.model)}}) {printer in Text(printer.name+" · "+printer.model).tag(printer.id)}
                            }.accessibilityIdentifier("sliceDestination")
                        }
                        if let selectedPrinter {LabeledContent("Slicen für",value:selectedPrinter.name+" · "+selectedPrinter.model).accessibilityIdentifier("sliceTargetMachine")}
                        Picker("Druckprofil",selection:$profile) {
                            if selectedMachine==nil || canUseProject {Text(canUseProject ? "Aus der 3MF übernehmen":"Bitte Druckprofil wählen").tag("")}
                            ForEach(matchingProfiles) {Text($0.name).tag($0.id)}
                        }.accessibilityIdentifier("sliceProfile")
                        if profile.isEmpty && project.hasProfile {LabeledContent("Drucker",value:project.printer);LabeledContent("Düse",value:project.nozzle+" mm");LabeledContent("Material",value:project.material)}
                        else if let selected=slicer.profiles.first(where:{$0.id==profile}) {Text(selected.material);Text(selected.process).foregroundStyle(.secondary);Text("Prüfe, dass Drucker, Düse und eingelegtes Material zu diesem Standardprofil passen.").font(.caption).foregroundStyle(.secondary)}
                        Picker("Druckfläche",selection:$bedType) {
                            if project.hasProfile {Text(project.bedType.isEmpty ? "Bambu-Standard: Cool Plate":"Aus 3MF: \(project.bedType)").tag("")}
                            Text("Texturierte PEI-Platte").tag("Textured PEI Plate")
                            Text("Glatte PEI / High Temp").tag("High Temp Plate")
                            Text("Cool Plate SuperTack").tag("Supertack Plate")
                            Text("Cool Plate").tag("Cool Plate")
                            Text("Engineering Plate").tag("Engineering Plate")
                            Text("3D-Effekt-Platte").tag("3D Effect Plate")
                        }
                        Text("Mit dem 3MF-Druckprofil bleiben auch die projektweiten Einstellungen erhalten. Ein Standardprofil ersetzt diese Einstellungen. Objekt-Bemalung und Modifikatoren bleiben am Modell. Der Stützen-Schalter im Viewer ändert nur die Vorschau.").font(.caption).foregroundStyle(.secondary)
                        if ["stl","obj","zip"].contains(source.pathExtension.lowercased()) {Text("STL-/OBJ-Geometrie wird in Millimetern unverändert ausgerichtet, auf die Druckfläche gesetzt und zentriert. Farben und Bildtexturen werden nicht automatisch Filamenten zugeordnet; geslicet wird mit dem gewählten Material.").font(.caption).foregroundStyle(.secondary)}
                    }.disabled(slicer.running || importing)
                    Section {NavigationLink {SlicerSettingsView(source:slicer.configurationSource,initialProfile:profile,plate:plate)} label:{Label("Slicer-Einstellungen",systemImage:"slider.horizontal.3")};if !preferences.overrides.isEmpty {Text("\(preferences.overrides.count) eigene Einstellungen überschreiben das Druckprofil.").font(.caption).foregroundStyle(.secondary)}}.disabled(slicer.running || importing)
                    if ["printer_model","printer_variant","nozzle_diameter","printer_technology"].contains(where:{preferences.overrides[$0] != nil}) {
                        Section {Button("Eigene Drucker- und Düsenwerte zurücksetzen") {for key in ["printer_model","printer_variant","nozzle_diameter","printer_technology"] {preferences.overrides.removeValue(forKey:key)}};Text("Andere eigene Einstellungen wie Schichthöhe und Stützen bleiben erhalten.").font(.caption).foregroundStyle(.secondary)}.disabled(slicer.running || importing)
                    }
                    Section {Text(project.engine).font(.caption).foregroundStyle(.secondary);Text("Unabhängige iOS-Portierung des Bambu-Studio-Kerns. Kein Produkt von Bambu Lab.").font(.caption).foregroundStyle(.secondary)}
                }
                if let error=slicer.error {Section {Label(error,systemImage:"exclamationmark.triangle").foregroundStyle(.orange)}}
            }
            .safeAreaInset(edge:.bottom) {if slicer.project != nil {slicingControls.padding(16).background(.ultraThinMaterial)}}
            .navigationTitle("Modell lokal slicen")
            .toolbar {ToolbarItem(placement:.cancellationAction) {Button("Schließen") {slicer.cancel();slicer.cleanup();dismiss()}.disabled(slicer.running || importing)}}
            .tint(accent)
        }
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled(slicer.running || slicer.preparing || importing)
        .task {
            await slicer.inspect(source)
            if cloud.credentials != nil,cloud.printers.isEmpty {await cloud.refresh()}
            if let project=slicer.project {
                plate=project.plates.contains(where:{$0.index==initialPlate}) ? initialPlate:(project.plates.first?.index ?? 0)
                selectedPrinterID=targetPrinter?.id ?? (cloud.printers.contains(where:{$0.id==preferences.printerID}) ? preferences.printerID:"")
                if let selectedMachine {profile=SliceProfile.preferred(for:selectedMachine,profiles:slicer.profiles,previous:preferences.profile)}
                else if !project.hasProfile {profile=preferences.profile}
                if !project.hasProfile {bedType="Textured PEI Plate"}
            }
        }
        .onChange(of:selectedPrinterID) {_,_ in if let selectedMachine {profile=SliceProfile.preferred(for:selectedMachine,profiles:slicer.profiles,previous:profile)}}
        .onDisappear {slicer.cancel();slicer.cleanup()}
    }
    @ViewBuilder private var slicingControls:some View {
        if slicer.running || importing {
            VStack(spacing:8) {ProgressView(value:Double(slicer.progress));Text(importing ? "Druckpaket in der Bibliothek speichern …":slicer.phaseText);Text("\(Int(slicer.progress*100)) %").monospacedDigit();Button("Slicen abbrechen",role:.destructive) {slicer.cancel()}.disabled(importing)}
        } else {
            Button {Task {do {let output=try await slicer.slice(source,profile:profile,plate:plate,bedType:bedType,overrides:preferences.overrides);guard let package=slicer.printPackage,let configuration=slicer.printConfiguration else {throw ViewerError.invalid("Das geslicte Druckpaket fehlt.")};if let selectedMachine {let plan=try BambuPrintPackage.read(package);guard BambuDispatchDescriptor.canonicalMachine(plan.printer)==selectedMachine else {throw ViewerError.invalid("Das gewählte Profil passt nicht zum Zieldrucker.")}};importing=true;defer {importing=false};try await finished(output,package,configuration,plate,selectedPrinter?.id);if !profile.isEmpty {preferences.profile=profile};if let selectedPrinter {preferences.printerID=selectedPrinter.id};slicer.cleanup();dismiss()} catch is CancellationError {} catch {slicer.error=error.localizedDescription}}} label:{Label("Lokal slicen",systemImage:"square.3.layers.3d").font(.headline).frame(maxWidth:.infinity,minHeight:44)}.buttonStyle(.borderedProminent).tint(accent).foregroundStyle(.black).disabled(profile.isEmpty && !canUseProject)
        }
    }

}
