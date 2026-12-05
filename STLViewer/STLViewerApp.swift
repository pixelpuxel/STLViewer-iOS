import SwiftUI
import UniformTypeIdentifiers

@main struct STLViewerApp: App {
    var body: some Scene {WindowGroup {ContentView()}}
}
@MainActor final class ViewerStore: ObservableObject {
    @Published var model:LoadedModel?
    @Published var busy=false
    @Published var error:String?
    @Published var recent:[URL]=[]
    @Published var source:URL?
    @Published var layer:Double=0
    @Published var plate="Modell"
    @Published var showSupports=true
    @Published var generatedGCode:URL?
    private var original:LoadedModel?
    private var generation=UUID()
    private var receivingShare=false
    private var library:URL {FileManager.default.urls(for:.documentDirectory,in:.userDomainMask)[0].appendingPathComponent("Modelle",isDirectory:true)}
    init() {refresh()}
    func refresh() {
        guard let e=FileManager.default.enumerator(at:library,includingPropertiesForKeys:[.contentModificationDateKey,.isRegularFileKey],options:[.skipsHiddenFiles]) else {recent=[];return}
        recent=e.compactMap {$0 as? URL}.filter { ["stl","obj","3mf","gcode","gco","g","zip"].contains($0.pathExtension.lowercased()) }.sorted { ((try? $0.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate) ?? .distantPast) > ((try? $1.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate) ?? .distantPast) }
    }
    func handleOpenURL(_ url:URL) {
        if url.scheme == SharedImportInbox.scheme {
            do { receiveShared(id:try SharedImportInbox.identifier(from:url)) }
            catch { self.error=error.localizedDescription }
        } else if url.isFileURL { open([url]) }
    }
    func receiveShared(id:UUID? = nil) {
        guard !receivingShare else {return}
        receivingShare=true
        Task {
            defer {receivingShare=false}
            do {
                let destination=library
                let files=try await Task.detached(priority:.userInitiated) {try SharedImportInbox.receive(into:destination,id:id)}.value
                refresh()
                if let primary=files.last {reopen(primary)}
            } catch {self.error=error.localizedDescription}
        }
    }
    func reopen(_ url:URL) {
        let siblings=(try? FileManager.default.contentsOfDirectory(at:url.deletingLastPathComponent(),includingPropertiesForKeys:nil)) ?? []
        open([url]+siblings.filter {ImportFileName.companionExtensions.contains($0.pathExtension.lowercased())},persist:false)
    }

    func open(_ urls:[URL], persist:Bool=true) {
        guard let first=urls.first(where:{!ImportFileName.companionExtensions.contains($0.pathExtension.lowercased())}) else {error="Bitte eine Modelldatei zusammen mit den zugehörigen Materialien auswählen.";return}
        busy=true;error=nil;let token=UUID();generation=token
        Task {
            do {
                let prepared=try await Task.detached(priority:.userInitiated) {() throws -> (LoadedModel,URL,String) in
                    let accessed=urls.filter {$0.startAccessingSecurityScopedResource()};defer {for url in accessed {url.stopAccessingSecurityScopedResource()}}
                    // Coordinated reads materialize iCloud and other File Provider documents.
                    var readError:Error?, result:LoadedModel?
                    var coordinationError:NSError?
                    NSFileCoordinator().coordinate(readingItemAt:first,options:.withoutChanges,error:&coordinationError) {readable in
                        do {result=try ModelLoader.load(url:readable,companions:urls)} catch {readError=error}
                    }
                    if let e=coordinationError ?? readError as NSError? {throw e}
                    guard let loaded=result else {throw ViewerError.invalid("Die Datei konnte nicht geöffnet werden.")}
                    var name=first.lastPathComponent
                    if !ImportFileName.modelExtensions.contains(first.pathExtension.lowercased()) {
                        let file=try FileHandle(forReadingFrom:first);defer {try? file.close()}
                        let prefix=try file.read(upToCount:64*1024) ?? Data()
                        let size=try first.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0
                        name=ImportFileName.resolve(suggested:nil,temporary:name,typeExtension:nil,prefix:prefix,totalBytes:size) ?? name
                    }
                    return (loaded,first,name)
                }.value
                guard generation == token else {return}
                var saved=prepared.1
                let importFolder=library.appendingPathComponent(UUID().uuidString,isDirectory:true)
                if persist {
                    try FileManager.default.createDirectory(at:importFolder,withIntermediateDirectories:true)
                    for url in urls {
                        let scoped=url.startAccessingSecurityScopedResource();defer {if scoped {url.stopAccessingSecurityScopedResource()}}
                        let name=url == first ? prepared.2:url.lastPathComponent
                        var target=importFolder.appendingPathComponent(name)
                        if target.standardizedFileURL != url.standardizedFileURL {
                            if FileManager.default.fileExists(atPath:target.path) {target=importFolder.appendingPathComponent(url.deletingPathExtension().lastPathComponent+"-"+UUID().uuidString.prefix(5)+"."+url.pathExtension)}
                            try FileManager.default.copyItem(at:url,to:target)
                        }
                        if url == first {saved=target}
                    }
                }
                generatedGCode=nil;source=saved;model=prepared.0;original=prepared.0;layer=Double(prepared.0.layers);plate="Modell";showSupports=true;refresh();busy=false
            } catch {guard generation == token else {return};self.error=error.localizedDescription;busy=false}
        }
    }
    func showPlate(_ path:String) {
        let token=UUID();generation=token;plate=path
        guard path != "Modell" else {model=original;layer=Double(model?.layers ?? 0);busy=false;return}
        guard let source else {return};busy=true
        let local=path == "Lokal geslict" ? generatedGCode:nil
        Task {do {
            let loaded=try await Task.detached(priority:.userInitiated) {
                if let local {return try ModelLoader.load(url:local)}
                let archive=try ModelArchive(data:Data(contentsOf:source))
                var model=try GCodeReader.read(String(decoding:archive.read(path),as:UTF8.self))
                model.name=(path as NSString).lastPathComponent;return model
            }.value
            guard generation == token else {return}
            model=loaded;layer=Double(loaded.layers);busy=false
        } catch {guard generation == token else {return};self.error=error.localizedDescription;busy=false}}
    }
    var canExportGCode:Bool {model?.format == "G-CODE" && !busy}
    func exportGCode() async throws -> GCodeExport {
        guard canExportGCode,let source else {throw ViewerError.invalid("Bitte zuerst eine geslicte Druckplatte auswählen.")}
        if plate == "Lokal geslict",let generatedGCode {return try await Task.detached(priority:.userInitiated) {try GCodeExport.read(source:generatedGCode)}.value}
        let selected=plate != "Modell" ? plate:plates.first
        return try await Task.detached(priority:.userInitiated) {try GCodeExport.read(source:source,plate:selected)}.value
    }
    func acceptSlice(_ url:URL,from originalSource:URL) async throws {
        let folder=library.appendingPathComponent(UUID().uuidString,isDirectory:true)
        let target=folder.appendingPathComponent(url.lastPathComponent)
        let loaded=try await Task.detached(priority:.userInitiated) {
            try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
            do {try FileManager.default.copyItem(at:url,to:target);return try ModelLoader.load(url:target)}
            catch {try? FileManager.default.removeItem(at:folder);throw error}
        }.value
        refresh()
        guard source == originalSource else {return}
        generatedGCode=target;model=loaded;plate="Lokal geslict";layer=Double(loaded.layers);showSupports=true
    }
    var plates:[String] {original?.plates ?? []}
    var canSlice:Bool {source != nil && ["STL","OBJ","3MF"].contains(original?.format ?? "")}
    func demo() {if let url=Bundle.main.url(forResource:"Cyber-Knoten",withExtension:"obj",subdirectory:"Samples") {open([url],persist:false)}}
}

private struct SlicePresentation:Identifiable {let url:URL;var id:URL {url}}

struct ContentView:View {
    @StateObject private var store=ViewerStore()
    @StateObject private var preferences=SlicerPreferences()
    @Environment(\.horizontalSizeClass) private var size
    @Environment(\.scenePhase) private var scenePhase
    @State private var importer=false
    @State private var exporter=false
    @State private var slicePresentation:SlicePresentation?
    @State private var exportDocument=GCodeDocument()
    @State private var exportName="Druckplatte.gcode"
    @State private var wireframe=false
    @State private var light=false
    @State private var info=false
    @State private var settings=false
    @State private var fullScreen=false
    @State private var tint=Color(red:0.19,green:0.86,blue:0.77)
    @State private var reset=0
    @State private var angle="Perspektive"
    private let accent=Color(red:0.3,green:0.94,blue:0.8)
    var body:some View {
        GeometryReader {proxy in
            let wide=proxy.size.width>760
            VStack(spacing:0) {
                if !fullScreen {header}
                if wide {
                    HStack(spacing:0) {workspace;Divider().overlay(.white.opacity(0.1));if !fullScreen {VStack(spacing:0) {sliceButton.padding(.horizontal,22).padding(.top,12);ScrollView {tools.padding(22)}}.frame(width:290).background(Color.white.opacity(0.025))}}
                } else {
                    workspace
                    if !fullScreen {VStack(spacing:0) {sliceButton.padding(.horizontal,18).padding(.vertical,8);ScrollView {tools.padding(18)}.frame(maxHeight:store.model == nil ? 220:245)}.background(Color.white.opacity(0.025))}
                }
            }
            .background(Color(red:0.035,green:0.055,blue:0.075)).foregroundStyle(.white)
            .overlay {if store.busy {ZStack {Color.black.opacity(0.45);VStack(spacing:16) {ProgressView().tint(accent);Text("Geometrie wird geladen …").font(.headline)}.padding(30).background(.ultraThinMaterial,in:RoundedRectangle(cornerRadius:24))}}}
        }
        .preferredColorScheme(.dark)
        .fileImporter(isPresented:$importer,allowedContentTypes:[.item],allowsMultipleSelection:true) {result in do {store.open(try result.get())} catch {store.error=error.localizedDescription}}
        .fileExporter(isPresented:$exporter,document:exportDocument,contentType:.data,defaultFilename:exportName) {result in
            if case .failure(let error)=result {store.error=error.localizedDescription}
        }
        .sheet(item:$slicePresentation) {presentation in
            SlicingSheet(source:presentation.url) {output in try await store.acceptSlice(output,from:presentation.url)}
        }
        .sheet(isPresented:$settings) {AppSettingsView()}
        .onOpenURL {store.handleOpenURL($0)}
        .onChange(of:scenePhase) {_,phase in if phase == .active {store.receiveShared()}}
        .alert("Datei konnte nicht verarbeitet werden",isPresented:Binding(get:{store.error != nil},set:{if !$0 {store.error=nil}})) {Button("OK") {store.error=nil}} message:{Text(store.error ?? "")}
        .sheet(isPresented:$info) {NavigationStack {ScrollView {VStack(alignment:.leading,spacing:20) {Text("Deine Modelle. Deine Bühne.").font(.largeTitle.bold());Text("STL Viewer öffnet STL, OBJ mit MTL- oder Vertexfarben, 3MF-Projekte und G-Code. Wähle OBJ, MTL und Bilder gemeinsam aus oder öffne ein vollständiges OBJ-ZIP. Dateien bleiben auf deinem Gerät.");Text("Bedienung").font(.title2.bold());Text("Ein Finger oder Apple Pencil: drehen. Zwei Finger: verschieben. Pinch: zoomen. Die Ansichtstasten richten die Kamera neu aus.");NavigationLink("Lizenzen und Quellcode") {SlicingLicenseView()};Text("3MF & Bambu").font(.title2.bold());Text("Unterstützt Komponenten, Transformationen, Standardfarben, Filamentzuordnungen und rekursiv unterteilte bemalte Dreiecke. OBJ-ZIPs unterstützen MTL-Materialfarben und UV-Bildtexturen. Bildtexturen in 3MF werden mit Ersatzfarbe und Hinweis dargestellt. Enthaltene Druckplatten lassen sich als G-Code öffnen. G-Code wird nur angezeigt und nie ausgeführt.");Text("STL enthält keine standardisierten Farben; die Modellfarbe lässt sich frei wählen. Maße bei STL/OBJ werden als Millimeter interpretiert.");Link("Datenschutzerklärung",destination:URL(string:"https://pixelpuxel.github.io/STLViewer-Support/datenschutz.html")!);Link("Support und Dateiformate",destination:URL(string:"https://pixelpuxel.github.io/STLViewer-Support/support.html")!);Link("Kontakt: stlviewer@post.schreiber.info",destination:URL(string:"mailto:stlviewer@post.schreiber.info")!)}.padding(24)}.navigationTitle("STL Viewer").toolbar {Button("Fertig") {info=false}}}.preferredColorScheme(.dark)}
        .task {store.receiveShared();if ProcessInfo.processInfo.arguments.contains("--demo") {store.demo()}}
        .environmentObject(preferences)
    }
    private var header:some View {
        HStack(spacing:12) {
            Image("Brand").resizable().scaledToFit().frame(width:42,height:42).clipShape(RoundedRectangle(cornerRadius:12)).accessibilityHidden(true)
            VStack(alignment:.leading,spacing:2) {Text("STL Viewer").font(.title3.weight(.bold));Text("DEIN MODELL. ALLE PERSPEKTIVEN.").font(.system(size:9,weight:.semibold,design:.monospaced)).tracking(1.2).foregroundStyle(accent)}
            Spacer()
            Button {settings=true} label:{Image(systemName:"gearshape").frame(width:42,height:44)}.accessibilityLabel("Einstellungen")
            Button {info=true} label:{Image(systemName:"info.circle").frame(width:42,height:44)}.accessibilityLabel("Informationen und Bedienung")
            Button {importer=true} label:{Image(systemName:"plus").font(.headline).frame(width:44,height:44).background(accent,in:RoundedRectangle(cornerRadius:14)).foregroundStyle(.black)}.accessibilityLabel("Dateien öffnen")
        }.padding(.horizontal,18).padding(.vertical,12)
    }
    private var workspace:some View {
        ZStack {
            if let model=store.model {
                Viewport(model:model,color:tint,wireframe:wireframe,layer:Int(store.layer),showSupports:store.showSupports,reset:reset,viewAngle:angle,light:light)
                VStack {HStack {Text(model.format).font(.system(.caption,design:.monospaced).bold()).padding(.horizontal,12).padding(.vertical,7).background(.ultraThinMaterial,in:Capsule());Spacer();Button {fullScreen.toggle()} label:{Image(systemName:fullScreen ? "arrow.down.right.and.arrow.up.left":"arrow.up.left.and.arrow.down.right").frame(width:44,height:44).background(.ultraThinMaterial,in:Circle())}.accessibilityLabel(fullScreen ? "Werkzeuge anzeigen":"Vollbild");Button {reset += 1} label:{Image(systemName:"arrow.counterclockwise").frame(width:44,height:44).background(.ultraThinMaterial,in:Circle())}.accessibilityLabel("Ansicht zurücksetzen")};Spacer();HStack {Label("Drehen · Verschieben · Zoomen",systemImage:"hand.draw").font(.caption).foregroundStyle(.secondary);Spacer()}.padding(10).background(.ultraThinMaterial,in:Capsule())}.padding(18)
            } else {
                VStack(spacing:20) {
                    Image("Brand").resizable().scaledToFit().frame(maxWidth:200,maxHeight:200).clipShape(RoundedRectangle(cornerRadius:42)).shadow(color:accent.opacity(0.12),radius:40)
                    VStack(spacing:8) {Text("Von Datei zu Wow.").font(.system(.largeTitle,design:.rounded).bold());Text("Entdecke deine 3D-Modelle.\nJede Facette. Jede Farbe.").multilineTextAlignment(.center).foregroundStyle(.secondary)}
                    Button {importer=true} label:{Label("Modell öffnen",systemImage:"folder.badge.plus").font(.headline).padding(.horizontal,26).padding(.vertical,15).background(accent,in:Capsule()).foregroundStyle(.black)}
                    Button("Cyber-Knoten entdecken") {store.demo()}.font(.subheadline).tint(accent)
                }.padding(24)
            }
        }.frame(maxWidth:.infinity,maxHeight:.infinity).clipped()
    }
    @ViewBuilder private var sliceButton:some View {
        if let source=store.source,store.canSlice {
            Button {slicePresentation=SlicePresentation(url:source)} label:{Label("Modell slicen",systemImage:"square.3.layers.3d").font(.headline).frame(maxWidth:.infinity,minHeight:44).background(accent.opacity(0.15),in:RoundedRectangle(cornerRadius:12))}.tint(accent).disabled(store.busy).accessibilityIdentifier("openSlicer")
        }
    }
    private var tools:some View {
        VStack(alignment:.leading,spacing:18) {
            if let model=store.model {
                VStack(alignment:.leading,spacing:6) {Text(model.name).font(.headline).lineLimit(2);Text(model.dimensions).font(.system(.caption,design:.monospaced)).foregroundStyle(accent);Text(model.layers>0 ? "\(model.layers) Schichten · \(model.parts.count) Pfadgruppen":"\(model.triangleCount.formatted()) \(model.triangleCount == 1 ? "Dreieck" : "Dreiecke") · \(model.parts.count) \(model.parts.count == 1 ? "Teil" : "Teile")").font(.caption).foregroundStyle(.secondary)}
                if !store.plates.isEmpty || store.generatedGCode != nil {Picker("Ansicht / Druckplatte",selection:Binding(get:{store.plate},set:{store.showPlate($0)})) {Text("3D-Modell").tag("Modell");if store.generatedGCode != nil {Text("Lokal geslict").tag("Lokal geslict")};ForEach(store.plates,id:\.self) {Text(($0 as NSString).lastPathComponent).tag($0)}}.tint(accent)}
                HStack {ForEach(["Perspektive","Oben","Vorne","Seite"],id:\.self) {item in Button {angle=item;reset += 1} label:{Image(systemName:item == "Perspektive" ? "cube":item == "Oben" ? "square.3.layers.3d.top.filled":item == "Vorne" ? "square":"square.split.2x1").frame(maxWidth:.infinity,minHeight:42).background(angle == item ? accent.opacity(0.2):Color.white.opacity(0.06),in:RoundedRectangle(cornerRadius:10))}.accessibilityLabel(item)}}.tint(accent)
                HStack {Toggle("Drahtgitter",isOn:$wireframe);Button {light.toggle()} label:{Image(systemName:light ? "moon":"sun.max").frame(width:44,height:44)}.accessibilityLabel("Hintergrund wechseln")}.font(.subheadline).tint(accent)
                if model.format == "STL" {ColorPicker("Modellfarbe",selection:$tint,supportsOpacity:false).font(.subheadline)}
                if model.layers>0 {VStack(alignment:.leading) {HStack {Text("Schichten");Spacer();Text("\(Int(store.layer)) / \(model.layers)").monospacedDigit().foregroundStyle(accent)}.font(.caption);Slider(value:$store.layer,in:0...Double(max(1,model.layers)),step:1).tint(accent).accessibilityLabel("Sichtbare Schichten")}}
                if model.parts.contains(where:{$0.isSupport}) {Toggle("Stützen anzeigen",isOn:$store.showSupports).font(.subheadline).tint(accent).accessibilityIdentifier("showSupports")}
                if store.canExportGCode {
                    Button {Task {do {let payload=try await store.exportGCode();exportDocument=GCodeDocument(data:payload.data);exportName=payload.filename;exporter=true} catch {store.error=error.localizedDescription}}} label:{Label("G-Code exportieren",systemImage:"square.and.arrow.up.on.square").font(.subheadline)}.tint(accent)
                    Text("Exportiert die vollständige Druckplatte. Ausgeblendete Stützen bleiben im G-Code enthalten.").font(.caption).foregroundStyle(.secondary)
                }
                ForEach(model.warnings,id:\.self) {Label($0,systemImage:"exclamationmark.circle").font(.caption).foregroundStyle(.orange)}
                if let source=store.source {ShareLink(item:source) {Label("Originaldatei teilen",systemImage:"square.and.arrow.up").font(.subheadline)}.tint(accent)}
            } else {Text("STL · OBJ · 3MF · G-CODE").font(.system(.caption,design:.monospaced).bold()).tracking(1).foregroundStyle(accent);Text("Aus Dateien, iCloud Drive oder über „Öffnen in“. OBJ und MTL gemeinsam auswählen.").font(.subheadline).foregroundStyle(.secondary)}
            if !store.recent.isEmpty {Divider();Text("DEINE MODELLE").font(.system(.caption2,design:.monospaced).bold()).tracking(1.5).foregroundStyle(.secondary);ForEach(store.recent.prefix(12),id:\.self) {url in Button {store.reopen(url)} label:{HStack {Image(systemName:"cube.transparent").foregroundStyle(accent);Text(url.deletingPathExtension().lastPathComponent).lineLimit(1);Spacer();Image(systemName:"chevron.right").font(.caption2)}.font(.subheadline).padding(.vertical,6)}.tint(.white).accessibilityIdentifier("recentFile."+url.lastPathComponent)}}
        }
    }
}

struct GCodeDocument:FileDocument {
    static var readableContentTypes:[UTType] {[.data]}
    var data=Data()
    init(data:Data=Data()) {self.data=data}
    init(configuration:ReadConfiguration) throws {data=configuration.file.regularFileContents ?? Data()}
    func fileWrapper(configuration:WriteConfiguration) throws -> FileWrapper {FileWrapper(regularFileWithContents:data)}
}
