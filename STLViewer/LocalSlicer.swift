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

/// Use the same triangulated geometry as the viewer, without changing axes,
/// scale, part positions or the original OBJ/MTL/texture files.
enum SlicingMesh {
    static func prepare(_ source:URL,in directory:URL) throws ->URL {
        if source.pathExtension.lowercased()=="3mf" {return source}
        let model=try ModelLoader.load(url:source)
        if model.format=="3MF" {
            let target=directory.appendingPathComponent("Projekt.3mf")
            try FileManager.default.copyItem(at:source,to:target);return target
        }
        guard ["STL","OBJ"].contains(model.format),model.triangleCount>0,model.triangleCount<=1_000_000 else {
            throw ViewerError.invalid("Bitte STL, OBJ oder 3MF mit höchstens einer Million Dreiecken zum Slicen öffnen.")
        }
        var data=Data(repeating:0,count:80)
        func append(_ value:UInt32) {var value=value.littleEndian;withUnsafeBytes(of:&value) {data.append(contentsOf:$0)}}
        data.reserveCapacity(84+model.triangleCount*50);append(UInt32(model.triangleCount))
        for part in model.parts where !part.lines {
            for index in stride(from:0,to:part.vertices.count,by:3) {
                append(0);append(0);append(0)
                for vertex in part.vertices[index..<index+3] {append(vertex.x.bitPattern);append(vertex.y.bitPattern);append(vertex.z.bitPattern)}
                data.append(contentsOf:[0,0])
            }
        }
        let target=directory.appendingPathComponent("Modell.stl")
        try data.write(to:target,options:.atomic);return target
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
    private var operation:SliceOperation?
    private var workingDirectory:URL?
    private var preparedSource:URL?
    private var inspectedSource:URL?
    var configurationSource:URL? {preparedSource}
    var phaseText:String {switch phase {case 0:return "Modell lesen";case 1:return "Druckprofil prüfen";case 2:return "Modell lokal slicen";case 3:return "G-Code schreiben";default:return "Abgeschlossen"}}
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
        running=true;error=nil;progress=0;phase=0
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
        _ = try await withTaskCancellationHandler {
            try await Task.detached(priority:.userInitiated) {
                try op.result(sv_slice_run(op.handle,input.path,profilePath,Int32(plate),output.path,folder.path,selectedBed,encoded))
            }.value
        } onCancel:{op.cancel()}
        progress=1;phase=4
        return output
    }
}

struct SlicingSheet:View {
    let source:URL
    let finished:(URL) async throws ->Void
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var preferences:SlicerPreferences
    @StateObject private var slicer=LocalSlicer()
    @State private var profile=""
    @State private var plate=0
    @State private var bedType=""
    @State private var importing=false
    private let accent=Color(red:0.3,green:0.94,blue:0.8)
    var body:some View {
        NavigationStack {
            Form {
                Section {Text(source.deletingPathExtension().lastPathComponent).font(.headline);Text("Slicing direkt auf diesem iPhone oder iPad. Das Modell wird dafür nicht hochgeladen.").font(.subheadline).foregroundStyle(.secondary)}
                if slicer.preparing {Section {ProgressView("Modell und Druckprofile werden gelesen …")}}
                if let project=slicer.project {
                    Section("Druckplatte") {Picker("Platte",selection:$plate) {ForEach(project.plates) {Text($0.name).tag($0.index)}}}.disabled(slicer.running || importing)
                    Section("Drucker und Material") {
                        Picker("Druckprofil",selection:$profile) {
                            Text(project.hasProfile ? "Aus der 3MF übernehmen":"Bitte Druckprofil wählen").tag("")
                            ForEach(slicer.profiles) {Text($0.name).tag($0.id)}
                        }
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
        .task {await slicer.inspect(source);if let project=slicer.project {plate=project.plates.first?.index ?? 0;if !project.hasProfile {bedType="Textured PEI Plate";profile=preferences.profile};}}
        .onDisappear {slicer.cancel();slicer.cleanup()}
    }
    @ViewBuilder private var slicingControls:some View {
        if slicer.running || importing {
            VStack(spacing:8) {ProgressView(value:Double(slicer.progress));Text(importing ? "Druckpfad in Bibliothek übernehmen …":slicer.phaseText);Text("\(Int(slicer.progress*100)) %").monospacedDigit();Button("Slicen abbrechen",role:.destructive) {slicer.cancel()}.disabled(importing)}
        } else {
            Button {Task {do {let output=try await slicer.slice(source,profile:profile,plate:plate,bedType:bedType,overrides:preferences.overrides);importing=true;defer {importing=false};try await finished(output);slicer.cleanup();dismiss()} catch is CancellationError {} catch {slicer.error=error.localizedDescription}}} label:{Label("Lokal slicen",systemImage:"square.3.layers.3d").font(.headline).frame(maxWidth:.infinity,minHeight:44)}.buttonStyle(.borderedProminent).tint(accent).foregroundStyle(.black).disabled(slicer.project?.hasProfile != true && profile.isEmpty)
        }
    }

}
