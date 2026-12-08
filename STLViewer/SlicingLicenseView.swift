import SwiftUI

struct SlicingLicenseView:View {
    private var files:[URL] {
        guard let directory=Bundle.main.url(forResource:"SlicingLicenses",withExtension:nil) else {return []}
        return ((try? FileManager.default.contentsOfDirectory(at:directory,includingPropertiesForKeys:nil)) ?? []).filter {$0.pathExtension=="txt"}.sorted {$0.lastPathComponent<$1.lastPathComponent}
    }
    var body:some View {
        List {
            Section {Text("STL Viewer enthält eine unabhängige iOS-Portierung des Bambu-Studio-Slicing-Kerns. Der zugehörige App-Quellcode, Anpassungen und Build-Anleitung stehen unter AGPL-3.0 bereit. Die lokale Netzwerklaufzeit verwendet Blink (ISC), epoll-shim (MIT) und GNU-Laufzeitbibliotheken. Das unveränderte Original-Bambu-Netzwerkmodul ist ein separater proprietärer Baustein und wird nicht als AGPL-Quellcode ausgegeben.");Link("Quellcode und Build-Anleitung",destination:URL(string:"https://github.com/pixelpuxel/STLViewer-iOS")!)}
            Section("Lizenztexte und Urheberhinweise") {ForEach(files,id:\.self) {file in NavigationLink(file.deletingPathExtension().lastPathComponent) {ScrollView {Text((try? String(contentsOf:file,encoding:.utf8)) ?? "Lizenztext konnte nicht gelesen werden.").font(.caption.monospaced()).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading).padding()}.navigationTitle(file.deletingPathExtension().lastPathComponent).toolbar {ShareLink(item:file)}}}}
        }.navigationTitle("Lizenzen und Quellcode")
    }
}
