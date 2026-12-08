import SwiftUI

struct BambuPrinterDetailView:View {
    let credentials:BambuSession
    let userID:String?
    let printer:BambuPrinter
    @StateObject private var live=BambuLivePrinter()
    @EnvironmentObject private var cloud:BambuCloudStore
    @Environment(\.scenePhase) private var phase
    var body:some View {
        Form {
            if !cloud.owns(credentials,userID:userID) {
                Section {Text("Die Bambu-Anmeldung wurde geändert. Bitte zur Druckerliste zurückkehren.")}
            } else {
            Section("Drucker") {
                LabeledContent("Name",value:printer.name)
                LabeledContent("Modell",value:printer.model)
                LabeledContent("Bambu Cloud",value:printer.online ? "Online":"Offline")
            }
            Section("Live-Status") {
                if let status=live.status {
                    LabeledContent("Druckstatus",value:stateName(status.state))
                    if let job=status.job,!job.isEmpty {LabeledContent("Druckauftrag",value:job)}
                    if let progress=status.progress {ProgressView(value:Double(progress),total:100);LabeledContent("Fortschritt",value:"\(progress) %")}
                    if let minutes=status.remainingMinutes,minutes>=0 {LabeledContent("Restzeit",value:"\(minutes) min")}
                    if let temperature=status.nozzleTemperature {LabeledContent("Düse",value:"\(temperature.formatted(.number.precision(.fractionLength(0)))) °C")}
                    if let temperature=status.bedTemperature {LabeledContent("Druckbett",value:"\(temperature.formatted(.number.precision(.fractionLength(0)))) °C")}
                    if let date=status.receivedAt {LabeledContent("Letzte Meldung") {Text(date,style:.relative).foregroundStyle(.secondary)}}
                } else if let error=live.error {Text(error).foregroundStyle(.orange)}
                else if userID==nil {Text("Die Kontoidentität konnte nicht bestätigt werden. Bitte zur Druckerliste zurückkehren und aktualisieren.")}
                else {ProgressView("Druckerstatus direkt von Bambu lesen …")}
                Button("Status neu verbinden") {connect()}.disabled(userID==nil || phase != .active)
            }
            if let status=live.status {
                Section("AMS-Belegung") {
                    if status.slots.isEmpty {Text("Noch keine vollständige AMS-Belegung gemeldet.").foregroundStyle(.secondary)}
                    ForEach(status.slots) {slot in
                        HStack {
                            Circle().fill(Color(red:Double(rgba(slot.color).x),green:Double(rgba(slot.color).y),blue:Double(rgba(slot.color).z))).frame(width:18,height:18).accessibilityHidden(true)
                            VStack(alignment:.leading) {Text(slot.title);Text(slot.material).font(.caption).foregroundStyle(.secondary)}
                            Spacer()
                            if let extruder=slot.extruder {Text(extruder==1 ? "Links":"Rechts").font(.caption).foregroundStyle(.secondary)}
                        }
                    }
                    if let date=status.inventoryAt {Text("Belegung gemeldet: \(date.formatted(date:.omitted,time:.standard))").font(.caption).foregroundStyle(.secondary)}
                    else {Text("Die AMS-Belegung ist noch nicht vollständig bestätigt.").font(.caption).foregroundStyle(.secondary)}
                }
            }
            Section("Druckversand") {
                Text("Öffne deine Datei im Viewer und wähle nach dem Slicing „An Drucker senden“. Bei einer bereits geslicten 3MF-Datei zuerst die gewünschte Druckplatte anzeigen. Vor dem Start werden Drucker, Düsen und AMS-Zuordnung geprüft.").font(.subheadline)
            }
            }
        }
        .navigationTitle(printer.name)
        .task {connect()}
        .onDisappear {live.stop()}
        .onChange(of:phase) {_,phase in if phase == .active {connect()} else {live.stop()}}
        .onChange(of:cloud.credentials?.token) {_,_ in connect()}
        .onChange(of:cloud.userID) {_,_ in connect()}
    }
    private func connect() {guard phase == .active,let userID,cloud.owns(credentials,userID:userID) else {live.stop();return};live.start(credentials:credentials,userID:userID,printer:printer)}
    private func stateName(_ state:String?)->String {
        switch state {case "IDLE":return "Bereit";case "RUNNING":return "Druckt";case "PREPARE":return "Vorbereitung";case "PAUSE":return "Pausiert";case "FINISH":return "Abgeschlossen";case "FAILED":return "Fehlgeschlagen";case "SLICING":return "Slicing";default:return state ?? "Noch nicht gemeldet"}
    }
}
