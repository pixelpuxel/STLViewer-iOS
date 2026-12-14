import SwiftUI
import UniformTypeIdentifiers

@main @MainActor struct STLViewerApp: App {
    @StateObject private var cloud=BambuCloudStore()
    @StateObject private var preferences=SlicerPreferences()
    @StateObject private var printing=BambuPrintManager()
    var body: some Scene {WindowGroup {ContentView().environmentObject(cloud).environmentObject(preferences).environmentObject(printing)}}
}
private struct PrintPresentation:Identifiable {let package:URL;let configuration:URL;var plate:Int=1;var printerID:String?=nil;var id:URL {package}}
private struct SlicePresentation:Identifiable {let url:URL;var target:BambuPrinter?=nil;var initialPlate=0;var returnToPrint=false;var id:URL {url}}
private struct ResliceRequest {let printer:BambuPrinter?;let source:URL?;let sourcePlate:Int;var returnToPrint=true}

struct ContentView:View {
    @StateObject private var store=ViewerStore()
    @EnvironmentObject private var preferences:SlicerPreferences
    @Environment(\.horizontalSizeClass) private var size
    @Environment(\.scenePhase) private var scenePhase
    @State private var importer=false
    @State private var exporter=false
    @State private var slicePresentation:SlicePresentation?
    @State private var printPresentation:PrintPresentation?
    @State private var pendingReslice:ResliceRequest?
    @State private var missingOriginalRequest:ResliceRequest?
    @State private var showMissingOriginal=false
    @State private var pendingPrintPrinterID:String?
    @State private var exportDocument=GCodeDocument()
    @State private var exportName="Druckplatte.gcode"
    @State private var wireframe=false
    @State private var filamentColors:[Int:Color]=[:]
    @State private var highlightSupports=true
    @State private var renderingSettings=false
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
            .overlay {if store.busy {ZStack {Color.black.opacity(0.45);VStack(spacing:16) {ProgressView().tint(accent);Text(store.locatingOriginal ? "Ausgangsmodell wird gesucht …":"Geometrie wird geladen …").font(.headline)}.padding(30).background(.ultraThinMaterial,in:RoundedRectangle(cornerRadius:24))}}}
        }
        .preferredColorScheme(.dark)
        .onChange(of:store.source) {_,_ in filamentColors=[:]}
        .fileImporter(isPresented:$importer,allowedContentTypes:[.item],allowsMultipleSelection:true) {result in
            do {
                let urls=try result.get(),request=pendingReslice;pendingReslice=nil
                store.open(urls,onOpened:{url in if let request {presentReslice(url,request:request)}})
            } catch {pendingReslice=nil;store.error=error.localizedDescription}
        }
        .fileExporter(isPresented:$exporter,document:exportDocument,contentType:.data,defaultFilename:exportName) {result in
            if case .failure(let error)=result {store.error=error.localizedDescription}
        }
        .sheet(item:$slicePresentation,onDismiss:{
            if let printerID=pendingPrintPrinterID,let package=store.generatedPrintPackage,let configuration=store.generatedPrintConfiguration {
                pendingPrintPrinterID=nil;printPresentation=PrintPresentation(package:package,configuration:configuration,plate:store.generatedPrintPlate,printerID:printerID)
            }
        }) {presentation in
            SlicingSheet(source:presentation.url,targetPrinter:presentation.target,initialPlate:presentation.initialPlate) {output,package,configuration,sourcePlate,printerID in
                try await store.acceptSlice(output,package:package,configuration:configuration,from:presentation.url,sourcePlate:sourcePlate)
                if presentation.returnToPrint {pendingPrintPrinterID=printerID ?? ""}
            }
        }
        .sheet(isPresented:$settings) {AppSettingsView()}
        .sheet(item:$printPresentation,onDismiss:{
            if let request=pendingReslice {pendingReslice=nil;requestSlicing(request)}
        }) {item in
            BambuPrintSheet(packageURL:item.package,configurationURL:item.configuration,plate:item.plate,preferredPrinterID:item.printerID,hasOriginalModel:store.reslicingSource != nil,reslice:{printer in
                pendingReslice=ResliceRequest(printer:printer,source:store.reslicingSource,sourcePlate:store.originalSlicePlate)
            })
        }
        .sheet(isPresented:$renderingSettings) {
            NavigationStack {
                ScrollView {VStack(alignment:.leading,spacing:22) {renderingControls}.padding(24)}
                    .navigationTitle("Farben & Darstellung")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {Button("Fertig") {renderingSettings=false}}
            }.preferredColorScheme(.dark)
        }
        .onOpenURL {store.handleOpenURL($0)}
        .onChange(of:scenePhase) {_,phase in if phase == .active {store.receiveShared()}}
        .alert(showMissingOriginal ? "Zum Neuslicen fehlt das 3D-Modell":"Datei konnte nicht verarbeitet werden",isPresented:Binding(get:{showMissingOriginal || store.error != nil},set:{if !$0 {showMissingOriginal=false;store.error=nil}})) {
            if showMissingOriginal {
                Button("Originalmodell auswählen") {pendingReslice=missingOriginalRequest;missingOriginalRequest=nil;importer=true}
                Button("Abbrechen",role:.cancel) {missingOriginalRequest=nil}
            } else {Button("OK") {store.error=nil}}
        } message:{Text(showMissingOriginal ? "Zu dieser Druckdatei ist kein verwendbares 3D-Ausgangsmodell zugeordnet. Neues Slicing benötigt das ursprüngliche STL-, OBJ- oder 3MF-Projekt. Die angezeigten Druckpfade allein reichen dafür nicht aus.":(store.error ?? ""))}

        .sheet(isPresented:$info) {NavigationStack {ScrollView {VStack(alignment:.leading,spacing:20) {Text("Deine Modelle. Deine Bühne.").font(.largeTitle.bold());Text("STL Viewer öffnet STL, OBJ mit MTL- oder Vertexfarben, 3MF-Projekte und G-Code. Wähle OBJ, MTL und Bilder gemeinsam aus oder öffne ein vollständiges OBJ-ZIP. Dateien bleiben auf deinem Gerät.");Text("Bedienung").font(.title2.bold());Text("Ein Finger oder Apple Pencil: drehen. Zwei Finger: verschieben. Pinch: zoomen. Die Ansichtstasten richten die Kamera neu aus.");NavigationLink("Lizenzen und Quellcode") {SlicingLicenseView()};Text("3MF & Bambu").font(.title2.bold());Text("Unterstützt Komponenten, Transformationen, Standardfarben, Filamentzuordnungen und rekursiv unterteilte bemalte Dreiecke. OBJ-ZIPs unterstützen MTL-Materialfarben und UV-Bildtexturen. Bildtexturen in 3MF werden mit Ersatzfarbe und Hinweis dargestellt. Enthaltene Druckplatten lassen sich als G-Code öffnen. Die Vorschau führt keinen G-Code aus. Ein Druck startet erst nach deiner Bestätigung im Versanddialog.");Text("STL enthält keine standardisierten Farben; die Modellfarbe lässt sich frei wählen. Maße bei STL/OBJ werden als Millimeter interpretiert.");Link("Datenschutzerklärung",destination:URL(string:"https://pixelpuxel.github.io/STLViewer-Support/datenschutz.html")!);Link("Support und Dateiformate",destination:URL(string:"https://pixelpuxel.github.io/STLViewer-Support/support.html")!);Link("Kontakt: stlviewer@post.schreiber.info",destination:URL(string:"mailto:stlviewer@post.schreiber.info")!)}.padding(24)}.navigationTitle("STL Viewer").toolbar {Button("Fertig") {info=false}}}.preferredColorScheme(.dark)}
        .task {store.receiveShared();if ProcessInfo.processInfo.arguments.contains("--demo") {store.demo()}}
    }
    private func requestSlicing(_ request:ResliceRequest) {
        let current=store.source
        Task {
            let source=await store.resolveReslicingSource()
            guard store.source==current else {return}
            if let source {
                let resolved=ResliceRequest(printer:request.printer,source:source,sourcePlate:store.originalSlicePlate,returnToPrint:request.returnToPrint)
                if source==store.source,store.canSlice {presentReslice(source,request:resolved)}
                else {store.reopen(source,onOpened:{presentReslice($0,request:resolved)})}
            } else {missingOriginalRequest=request;showMissingOriginal=true}
        }
    }
    private func presentReslice(_ url:URL,request:ResliceRequest) {
        guard store.canSlice else {store.error="Bitte die ursprüngliche STL-, OBJ- oder 3MF-Datei mit Modellgeometrie auswählen.";return}
        slicePresentation=SlicePresentation(url:url,target:request.printer,initialPlate:request.sourcePlate,returnToPrint:request.returnToPrint)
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
                Viewport(model:model,color:tint,wireframe:wireframe,layer:Int(store.layer),showSupports:store.showSupports,filamentColors:filamentColors,highlightSupports:highlightSupports,reset:reset,viewAngle:angle,light:light)
                VStack {HStack {Text(model.format).font(.system(.caption,design:.monospaced).bold()).padding(.horizontal,12).padding(.vertical,7).background(.ultraThinMaterial,in:Capsule());Spacer();Button {fullScreen.toggle()} label:{Image(systemName:fullScreen ? "arrow.down.right.and.arrow.up.left":"arrow.up.left.and.arrow.down.right").frame(width:44,height:44).background(.ultraThinMaterial,in:Circle())}.accessibilityLabel(fullScreen ? "Werkzeuge anzeigen":"Vollbild");Button {reset += 1} label:{Image(systemName:"arrow.counterclockwise").frame(width:44,height:44).background(.ultraThinMaterial,in:Circle())}.accessibilityLabel("Ansicht zurücksetzen")};Spacer();HStack {Button {renderingSettings=true} label:{Label("Farben & Darstellung",systemImage:"slider.horizontal.3").font(.subheadline.weight(.semibold)).frame(minHeight:32)}.tint(accent).accessibilityIdentifier("renderingSettings");Spacer()}.padding(10).background(.ultraThinMaterial,in:Capsule())}.padding(18)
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
        VStack(spacing:8) {
            if store.plate=="Lokal geslict",let package=store.generatedPrintPackage,let configuration=store.generatedPrintConfiguration {
                Button {printPresentation=PrintPresentation(package:package,configuration:configuration,plate:store.generatedPrintPlate)} label:{Label("An Drucker senden",systemImage:"printer.fill").font(.headline).frame(maxWidth:.infinity,minHeight:44).background(accent,in:RoundedRectangle(cornerRadius:12)).foregroundStyle(.black)}.disabled(store.busy).accessibilityIdentifier("sendToBambuPrinter")
            }
            if store.canPreparePrintTransport {
                Button {Task {await store.prepareImportedPrintTransport();if let package=store.generatedPrintPackage,let configuration=store.generatedPrintConfiguration {printPresentation=PrintPresentation(package:package,configuration:configuration,plate:store.generatedPrintPlate)}}} label:{Label("An Drucker senden",systemImage:"printer.fill").font(.headline).frame(maxWidth:.infinity,minHeight:44).background(accent,in:RoundedRectangle(cornerRadius:12)).foregroundStyle(.black)}.accessibilityIdentifier("prepareBambuTransport")
            }
            if store.source != nil,store.canSlice || store.model?.format=="G-CODE" {
                Button {
                    let request=ResliceRequest(printer:nil,source:store.reslicingSource,sourcePlate:store.originalSlicePlate,returnToPrint:false)
                    requestSlicing(request)
                } label:{Label(store.model?.format=="G-CODE" ? (store.reslicingSource==nil ? "Neu slicen":"Neu slicen · Drucker wählen"):"Modell slicen · Drucker wählen",systemImage:"square.3.layers.3d").font(.headline).frame(maxWidth:.infinity,minHeight:44).background(accent.opacity(0.15),in:RoundedRectangle(cornerRadius:12))}.tint(accent).disabled(store.busy).accessibilityIdentifier("openSlicer")
            }
        }
    }
    @ViewBuilder private var renderingControls:some View {
        if let model=store.model {
                HStack {if model.layers == 0 {Toggle("Drahtgitter",isOn:$wireframe).accessibilityIdentifier("wireframe")};Button {light.toggle()} label:{Image(systemName:light ? "moon":"sun.max").frame(width:44,height:44)}.accessibilityLabel("Hintergrund wechseln")}.font(.subheadline).tint(accent)
                if model.format == "STL" {ColorPicker("Modellfarbe",selection:$tint,supportsOpacity:false).font(.subheadline)}
                if model.layers>0 {VStack(alignment:.leading) {HStack {Text("Schichten");Spacer();Text("\(Int(store.layer)) / \(model.layers)").monospacedDigit().foregroundStyle(accent)}.font(.caption);Slider(value:$store.layer,in:0...Double(max(1,model.layers)),step:1).tint(accent).accessibilityLabel("Sichtbare Schichten")}}
                let filaments=model.filamentPalette.keys.sorted()
                if !filaments.isEmpty {
                    Text("FILAMENTFARBEN · VORSCHAU").font(.caption.bold()).foregroundStyle(.secondary)
                    ForEach(filaments,id:\.self) {id in
                        let base=model.filamentPalette[id] ?? SIMD4<Float>(0.5,0.5,0.5,1)
                        ColorPicker("Filament \(id+1)",selection:Binding(get:{filamentColors[id] ?? Color(red:Double(base.x),green:Double(base.y),blue:Double(base.z))},set:{filamentColors[id]=$0}),supportsOpacity:false).accessibilityIdentifier("filamentColor.\(id)")
                    }
                    if !filamentColors.isEmpty {Button("Originalfarben wiederherstellen") {filamentColors=[:]}.tint(accent)}
                    Text("Diese Farbauswahl ändert die Vorschau. Die Druckfarben werden über Materialprofil und AMS-Zuordnung festgelegt.").font(.caption).foregroundStyle(.secondary)
                }
                if model.parts.contains(where:{$0.isSupport}) {Toggle("Stützen farblich hervorheben",isOn:$highlightSupports).font(.subheadline).tint(.orange).accessibilityIdentifier("highlightSupports")}
                if model.parts.contains(where:{$0.isSupport}) {Toggle("Stützen anzeigen",isOn:$store.showSupports).font(.subheadline).tint(accent).accessibilityIdentifier("showSupports")}
        }
    }
    private var tools:some View {
        VStack(alignment:.leading,spacing:18) {
            if let model=store.model {
                VStack(alignment:.leading,spacing:6) {Text(model.name).font(.headline).lineLimit(2);Text(model.dimensions).font(.system(.caption,design:.monospaced)).foregroundStyle(accent);Text(model.layers>0 ? "\(model.layers) Schichten · \(model.parts.count) Pfadgruppen":"\(model.triangleCount.formatted()) \(model.triangleCount == 1 ? "Dreieck" : "Dreiecke") · \(model.parts.count) \(model.parts.count == 1 ? "Teil" : "Teile")").font(.caption).foregroundStyle(.secondary)}
                if !store.plates.isEmpty || store.generatedGCode != nil {Picker("Ansicht / Druckplatte",selection:Binding(get:{store.plate},set:{store.showPlate($0)})) {Text("3D-Modell").tag("Modell");if store.generatedGCode != nil {Text("Lokal geslict").tag("Lokal geslict")};ForEach(store.plates,id:\.self) {Text(($0 as NSString).lastPathComponent).tag($0)}}.tint(accent)}
                HStack {ForEach(["Perspektive","Oben","Vorne","Seite"],id:\.self) {item in Button {angle=item;reset += 1} label:{Image(systemName:item == "Perspektive" ? "cube":item == "Oben" ? "square.3.layers.3d.top.filled":item == "Vorne" ? "square":"square.split.2x1").frame(maxWidth:.infinity,minHeight:42).background(angle == item ? accent.opacity(0.2):Color.white.opacity(0.06),in:RoundedRectangle(cornerRadius:10))}.accessibilityLabel(item)}}.tint(accent)
                if store.canExportGCode {
                    Button {Task {do {let payload=try await store.exportGCode();exportDocument=GCodeDocument(data:payload.data);exportName=payload.filename;exporter=true} catch {store.error=error.localizedDescription}}} label:{Label("G-Code exportieren",systemImage:"square.and.arrow.up.on.square").font(.subheadline)}.tint(accent)
                    Text("Exportiert die vollständige Druckplatte. Ausgeblendete Stützen bleiben im G-Code enthalten.").font(.caption).foregroundStyle(.secondary)
                }
                if store.plate == "Lokal geslict",let package=store.generatedPrintPackage {
                    ShareLink(item:package) {Label("Bambu-Druckpaket exportieren",systemImage:"shippingbox").font(.subheadline).frame(minHeight:44,alignment:.leading)}.tint(accent).accessibilityIdentifier("exportPrintPackage")
                    Text("Geslicte 3MF mit Druckprofil und Materialzuordnung. Bleibt in deiner Bibliothek gespeichert.").font(.caption).foregroundStyle(.secondary)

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
