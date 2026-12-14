import SwiftUI

struct BambuPrintSheet:View {
    let packageURL:URL
    let configurationURL:URL
    var plate:Int=1
    var preferredPrinterID:String?=nil
    var hasOriginalModel=false
    var reslice:((BambuPrinter?)->Void)?=nil
    @EnvironmentObject private var cloud:BambuCloudStore
    @EnvironmentObject private var printing:BambuPrintManager
    @EnvironmentObject private var preferences:SlicerPreferences
    @Environment(\.dismiss) private var dismiss
    @State private var selectedPrinter=""
    @State private var localError:String?
    @State private var filePlan:BambuPrintPackage?
    @State private var readingFile=true
    private var ownsPresentation:Bool {printing.matches(package:packageURL,configuration:configurationURL,plate:plate)}
    private var ownsSelection:Bool {ownsPresentation && printing.printer?.id==selectedPrinter}
    private var chosen:BambuPrinter? {supported.first {$0.id==selectedPrinter}}
    private var compatible:Bool {guard let filePlan,let chosen else {return false};return BambuDispatchDescriptor.canonicalMachine(filePlan.printer)==BambuDispatchDescriptor.canonicalMachine(chosen.model)}
    private var canEditDestination:Bool {
        !readingFile && BambuPrintManager.permitsDestinationChange(active:printing.connectionActive,ownsPresentation:ownsPresentation,passedStart:printing.hasPassedStartGate,phase:printing.phase)
    }
    private var supported:[BambuPrinter] {
        cloud.printers.filter {["Bambu Lab X1 Carbon","Bambu Lab H2D","Bambu Lab H2C","Bambu Lab X2D"].contains(BambuDispatchDescriptor.canonicalMachine($0.model))}
    }
    var body:some View {
        NavigationStack {
            Form {
                if printing.hasUncertainReceipt && (!printing.connectionActive || printing.phase == .unknown || !ownsPresentation) {
                    Section("Vorheriger Versand") {
                        Text("Der letzte Druckstart ist nicht eindeutig bestätigt. Prüfe den Drucker, damit kein Auftrag doppelt gestartet wird.").foregroundStyle(.orange)
                        Toggle("Drucker geprüft – erneut vorbereiten",isOn:$printing.acknowledgedUncertain)
                    }
                }
                Section("Druckdatei") {
                    Text(packageURL.deletingPathExtension().lastPathComponent).font(.headline)
                    if let filePlan {LabeledContent("Geslict für",value:BambuDispatchDescriptor.canonicalMachine(filePlan.printer)).accessibilityIdentifier("slicedMachine");LabeledContent("Düsen im Druckprofil",value:filePlan.nozzles.joined(separator:" / ")+" mm")}
                    if readingFile {ProgressView("Druckprofil der Datei lesen …")}
                    if ownsSelection,let descriptor=printing.descriptor {LabeledContent("Druckplatte",value:bedName(descriptor.bedType))}
                    Text("Slicing und Aufbereitung bleiben auf deinem Gerät. Die Übertragung geht direkt an Bambu und den gewählten Drucker.").font(.caption).foregroundStyle(.secondary)
                }
                if let reslice {
                    Section("Modell und Zieldrucker") {
                        Button(hasOriginalModel ? "Neu slicen · Drucker wählen":"Originalmodell wählen und neu slicen") {
                            guard canEditDestination else {return}
                            if printing.connectionActive,ownsPresentation {printing.cancel()}
                            if let chosen {preferences.printerID=chosen.id}
                            reslice(chosen);dismiss()
                        }.disabled(!canEditDestination).accessibilityIdentifier("resliceForPrinter")
                        if !hasOriginalModel {Text("Wähle die ursprüngliche STL-, OBJ- oder 3MF-Modelldatei. G-Code allein enthält keine erneut slicbare Modellgeometrie.").font(.caption).foregroundStyle(.secondary)}
                    }
                }
                if cloud.credentials==nil {
                    Section {NavigationLink("Bambu-Konto verbinden") {BambuCloudView()}}
                } else {
                    Section("Drucker") {
                        if supported.isEmpty {Text("Kein unterstützter Drucker im Konto gefunden.").foregroundStyle(.secondary)}
                        Picker("Drucker",selection:Binding(get:{selectedPrinter},set:{if canEditDestination {selectedPrinter=$0}})) {
                            Text("Bitte auswählen").tag("")
                            ForEach(supported) {printer in Text(printer.name+" · "+printer.model+(printer.online ? "":" · Offline")).tag(printer.id)}
                        }.disabled(!canEditDestination).accessibilityIdentifier("printDestination")
                        if let printer=supported.first(where:{$0.id==selectedPrinter}) {LabeledContent("Modell",value:printer.model)}
                        if ownsPresentation,printing.connectionActive,!printing.hasPassedStartGate {
                            Text(printing.phase == .cancelled ? "Die vorherige Verbindung wird beendet. Du kannst den Zieldrucker bereits ändern oder neu slicen.":"Ein anderer Zieldrucker beendet die aktuelle Vorbereitung. Zum Wechsel auf ein anderes Modell neu slicen.").font(.caption).foregroundStyle(.secondary)
                        }
                        if let filePlan,let chosen,!compatible {
                            Text("Diese Datei wurde für \(BambuDispatchDescriptor.canonicalMachine(filePlan.printer)) geslict. \(chosen.name) ist ein \(BambuDispatchDescriptor.canonicalMachine(chosen.model)). Für diesen Drucker müssen die Druckpfade neu berechnet werden.").foregroundStyle(.orange).accessibilityIdentifier("printerProfileMismatch")
                        }
                        if printing.connectionActive && !ownsPresentation {Text("In einem anderen Fenster wird bereits ein Druckauftrag vorbereitet oder übertragen.").foregroundStyle(.secondary)}
                        if !printing.connectionActive {
                            Button("Drucker verbinden") {
                                guard let printer=supported.first(where:{$0.id==selectedPrinter}) else {return}
                                printing.connect(packageURL:packageURL,configuration:configurationURL,plate:plate,printer:printer,cloud:cloud)
                            }.disabled(!compatible || chosen?.online != true || readingFile).accessibilityIdentifier("connectPrintModule")
                        }
                        if ownsSelection,printing.phase == .connecting {ProgressView(printing.message);Text("Die erste Verbindung benötigt etwas Zeit. Du kannst die Filamente bereits prüfen.").font(.caption).foregroundStyle(.secondary)}
                        else if ownsSelection,!printing.message.isEmpty {Text(printing.message).foregroundStyle(printing.phase == .confirmed ? .green:.secondary)}
                        if ownsSelection,printing.phase == .ready {Button("Belegung aktualisieren") {printing.refreshInventory()}}
                        Button("Druckerliste aktualisieren") {Task {await cloud.refresh();localError=cloud.error}}.disabled(cloud.busy || !canEditDestination).accessibilityIdentifier("refreshPrintDestinations")
                        NavigationLink("Bambu-Konto & Drucker") {BambuCloudView()}
                    }
                    if ownsSelection,compatible,[.connecting,.ready,.checking,.sending,.accepted,.confirmed,.unknown].contains(printing.phase),let descriptor=printing.descriptor {
                        let pre=try? printing.preflight()
                        Section("Filamente · AMS-Zuordnung") {
                            ForEach(descriptor.filaments.indices,id:\.self) {index in
                                let filament=descriptor.filaments[index]
                                let id=filament["id"] as? String ?? String(index)
                                let row=pre?.rows.first(where:{$0["id"] as? String==id}) ?? [:]
                                let selected=row["selectedSlotId"] as? String ?? ""
                                VStack(alignment:.leading,spacing:10) {
                                    HStack {
                                        Circle().fill(swatch(filament["color"] as? String ?? "")).frame(width:18,height:18)
                                        Text("Filament \((Int(id) ?? index)+1) · \(filament["type"] as? String ?? "")").font(.headline)
                                    }
                                    Picker("AMS-Fach",selection:Binding(get:{selected},set:{printing.select(filament:id,slot:$0)})) {
                                        Text("Bitte auswählen").tag("")
                                        ForEach((pre?.slots ?? []).indices,id:\.self) {i in
                                            let slot=pre!.slots[i]
                                            Text("\(slot["label"] as? String ?? "AMS") · \(slot["material"] as? String ?? "")").tag(slot["id"] as? String ?? "")
                                        }
                                    }.accessibilityIdentifier("amsMapping.\(id)")
                                    if let slot=pre?.slots.first(where:{$0["id"] as? String==selected}) {
                                        HStack {Text("Eingelegte Farbe").font(.caption);Circle().fill(swatch(slot["color"] as? String ?? "")).frame(width:18,height:18)}
                                        Toggle("Abweichende Farbe verwenden",isOn:Binding(get:{printing.assignments.first(where:{$0["filamentId"] as? String==id})?["confirmColorChange"] as? Bool==true},set:{printing.confirmColour($0,filament:id,slot:selected)})).font(.subheadline)
                                        if row["savedProfileConfirmationAvailable"] as? Bool==true {
                                            Toggle("Geslictes Dateiprofil unverändert verwenden",isOn:Binding(get:{row["savedProfileConfirmed"] as? Bool==true},set:{value in do {try printing.confirmProfile(value,filament:id,slot:selected)} catch {localError=error.localizedDescription}})).font(.subheadline)
                                            Text("Temperaturen und Materialeinstellungen bleiben aus dieser Druckdatei erhalten. Bei einem anderen Material mit dessen Profil neu slicen.").font(.caption).foregroundStyle(.secondary)
                                        }
                                    }
                                }.padding(.vertical,6)
                            }
                            ForEach(pre?.issues ?? [],id:\.self) {Text($0).font(.caption).foregroundStyle(.orange)}
                        }.disabled(printing.phase != .ready && printing.phase != .connecting)
                        Section("Druckoptionen") {
                            Toggle("Druckbett nivellieren",isOn:$printing.options.bedLeveling)
                            Toggle("Fluss kalibrieren",isOn:$printing.options.flowCalibration)
                            Toggle("Vibrationen kalibrieren",isOn:$printing.options.vibrationCalibration)
                            Toggle("Erste Schicht prüfen",isOn:$printing.options.firstLayerInspection)
                            Toggle("Zeitraffer aufnehmen",isOn:$printing.options.timelapse)
                            if descriptor.machine != "Bambu Lab X1 Carbon" {Toggle("Düsenversatz kalibrieren",isOn:$printing.options.offsetCalibration)}
                        }.disabled(printing.phase != .ready)
                        Section {
                            Button {printing.startPrint(expectedPackage:packageURL,configuration:configurationURL,plate:plate)} label:{Label("Jetzt drucken",systemImage:"printer.fill").font(.headline).frame(maxWidth:.infinity,minHeight:44)}
                                .disabled(printing.phase != .ready || pre?.valid != true).accessibilityIdentifier("startBambuCloudPrint")
                            Text("Startet den Druck auf \(printing.printer?.name ?? "dem gewählten Drucker"). Druckplatte und Filamente vorher prüfen.").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                if let error=localError ?? (ownsSelection ? printing.error:nil) {Section {Text(error).foregroundStyle(.orange)}}
                if ownsPresentation && printing.connectionActive && ![.accepted,.confirmed].contains(printing.phase) {
                    Section {Button(printing.hasPassedStartGate ? "Übertragung abbrechen":"Verbindung beenden",role:.destructive) {printing.cancel()}}
                }
            }
            .navigationTitle("An Drucker senden").navigationBarTitleDisplayMode(.inline)
            .toolbar {ToolbarItem(placement:.confirmationAction) {Button("Fertig") {if ownsPresentation && !printing.hasPassedStartGate {printing.cancel()};dismiss()}.disabled(ownsPresentation && (printing.phase == .checking || printing.phase == .sending))}}
            .interactiveDismissDisabled(ownsPresentation && (printing.phase == .checking || printing.phase == .sending))
             .task {
                do {filePlan=try await Task.detached {try BambuPrintPackage.read(packageURL,plate:plate)}.value}
                catch {localError=error.localizedDescription}
                readingFile=false
                if cloud.credentials != nil,(cloud.printers.isEmpty || cloud.userID==nil) {await cloud.refresh()}
                if selectedPrinter.isEmpty,let filePlan {
                    selectedPrinter=BambuDispatchDescriptor.preferredPrinter(for:filePlan.printer,among:supported,preferredID:preferredPrinterID ?? preferences.printerID)
                }
            }
            .onChange(of:selectedPrinter) {old,new in localError=nil;if !old.isEmpty,old != new,printing.connectionActive,ownsPresentation,canEditDestination {printing.cancel()}}
            .onChange(of:cloud.credentials?.token) {_,_ in if !printing.ownsAccount {printing.cancel()}}
            .onDisappear {if ownsPresentation && !printing.hasPassedStartGate {printing.cancel()}}
        }.preferredColorScheme(.dark)
    }
    private func swatch(_ value:String)->Color {let c=rgba(value);return Color(red:Double(c.x),green:Double(c.y),blue:Double(c.z))}
    private func bedName(_ value:String)->String { ["hot_plate":"Glatte PEI-Platte","textured_plate":"Strukturierte PEI-Platte","cool_plate":"Cool Plate","eng_plate":"Engineering Plate","supertack_plate":"SuperTack","3d_effect_plate":"3D-Effekt-Platte"][value] ?? value }
}
