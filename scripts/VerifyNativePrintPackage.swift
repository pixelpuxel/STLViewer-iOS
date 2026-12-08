import Foundation

@main struct VerifyNativePrintPackage {
    @MainActor static func main() async throws {
        if CommandLine.arguments.count==7,CommandLine.arguments[1]=="--verify-store" {
            let source=URL(fileURLWithPath:CommandLine.arguments[2]),gcode=URL(fileURLWithPath:CommandLine.arguments[3]),package=URL(fileURLWithPath:CommandLine.arguments[4]),configuration=URL(fileURLWithPath:CommandLine.arguments[5]),folder=URL(fileURLWithPath:CommandLine.arguments[6],isDirectory:true)
            let inputs=folder.appendingPathComponent("Inputs",isDirectory:true),library=folder.appendingPathComponent("Library",isDirectory:true)
            try FileManager.default.createDirectory(at:inputs,withIntermediateDirectories:true)
            let codeCopy=inputs.appendingPathComponent("Druckplatte.gcode"),packageCopy=inputs.appendingPathComponent("Druckplatte.gcode.3mf")
            let configurationCopy=inputs.appendingPathComponent("Druckplatte.config.3mf")
            try FileManager.default.copyItem(at:gcode,to:codeCopy);try FileManager.default.copyItem(at:package,to:packageCopy)
            try FileManager.default.copyItem(at:configuration,to:configurationCopy)
            let original=try Data(contentsOf:source),store=ViewerStore(library:library)
            store.open([source],persist:false)
            for _ in 0..<200 {if !store.busy {break};try await Task.sleep(nanoseconds:50_000_000)}
            guard store.error==nil,!store.busy,store.source==source else {throw ViewerError.invalid("Quelldatei konnte nicht zum Speichertest geöffnet werden.")}
            try await store.acceptSlice(codeCopy,package:packageCopy,configuration:configurationCopy,from:source)
            guard let saved=store.generatedPrintPackage,let savedCode=store.generatedGCode,let savedConfiguration=store.generatedPrintConfiguration,store.recent.contains(saved),!store.recent.contains(savedConfiguration),store.source==source else {throw ViewerError.invalid("Druckpaket wurde nicht in die Bibliothek übernommen.")}
            try FileManager.default.moveItem(at:inputs,to:folder.appendingPathComponent("InputsClosed"))
            try BambuPrintPackage.read(saved,expectedGCode:savedCode).validateConfiguration(savedConfiguration)
            let before=Set(store.recent)
            let wrong=folder.appendingPathComponent("Andere-Datei.gcode")
            try Data("M83\nG1 X1 Y2 Z0.2 E1\n".utf8).write(to:wrong)
            var rejected=false
            do {try await store.acceptSlice(wrong,package:saved,from:source)} catch {rejected=true}
            store.refresh()
            guard rejected,Set(store.recent)==before else {throw ViewerError.invalid("Ein Paket mit abweichenden Druckanweisungen wurde nicht vollständig zurückgerollt.")}
            let reopened=ViewerStore(library:library);reopened.reopen(saved)
            for _ in 0..<200 {if !reopened.busy {break};try await Task.sleep(nanoseconds:50_000_000)}
            guard reopened.model?.format=="G-CODE",reopened.error==nil,try Data(contentsOf:source)==original else {throw ViewerError.invalid("Gespeichertes Paket lässt sich nicht erneut öffnen oder die Quelle wurde verändert.")}
            print("{\"storeVerified\":true,\"rollbackVerified\":true,\"sourceUnchanged\":true}");return
        }
        if CommandLine.arguments.count==4,CommandLine.arguments[1]=="--prepare-mesh" {
            let source=URL(fileURLWithPath:CommandLine.arguments[2]),folder=URL(fileURLWithPath:CommandLine.arguments[3],isDirectory:true)
            try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
            print(try SlicingMesh.prepare(source,in:folder).path);return
        }
        guard [4,5].contains(CommandLine.arguments.count) else {throw ViewerError.invalid("G-Code, Druckpaket und erwartetes Druckermodell angeben.")}
        let gcode=URL(fileURLWithPath:CommandLine.arguments[1]),url=URL(fileURLWithPath:CommandLine.arguments[2])
        let package=try BambuPrintPackage.read(url,expectedGCode:gcode)
        guard package.printer==CommandLine.arguments[3],package.plate==1,!package.filaments.isEmpty else {throw ViewerError.invalid("Geslicte Druckerkonfiguration stimmt nicht überein.")}
        let archive=try ModelArchive(data:Data(contentsOf:url))
        guard archive.entries.keys.filter({$0.hasSuffix(".gcode")})==["Metadata/plate_1.gcode"],
              !archive.entries.keys.contains(where:{$0.hasPrefix("3D/Objects/")}),
              try ModelLoader.load(url:url).format=="G-CODE" else {throw ViewerError.invalid("Paket enthält andere Platten/Geometrie oder lässt sich nicht erneut öffnen.")}
        let root=try XMLTree.parse(archive.read("3D/3dmodel.model"))
        guard root.child("resources")?.all("object").isEmpty ?? true else {throw ViewerError.invalid("Quellgeometrie im Transportpaket.")}
        try package.verifyUnchanged()
        if CommandLine.arguments.count==5 {try package.validateConfiguration(URL(fileURLWithPath:CommandLine.arguments[4]))}
        // Change only a ZIP directory timestamp: still a structurally valid
        // archive with identical G-code, but no longer the approved bytes.
        let changed=url.deletingLastPathComponent().appendingPathComponent("integrity-check-"+UUID().uuidString+".3mf")
        var mutable=try Data(contentsOf:url)
        guard let directory=(0..<(mutable.count-46)).first(where:{mutable.u32($0)==0x02014b50}) else {throw ViewerError.invalid("ZIP-Verzeichnis fehlt.")}
        try mutable.write(to:changed)
        let approved=try BambuPrintPackage.read(changed)
        mutable[directory+12] ^= 1;try mutable.write(to:changed)
        _ = try BambuPrintPackage.read(changed,expectedGCode:gcode)
        var rejected=false
        do {try approved.verifyUnchanged()} catch {rejected=true}
        guard rejected else {throw ViewerError.invalid("Geändertes, aber gültiges Paket wurde mit veralteter Freigabe akzeptiert.")}
        let model=try ModelLoader.load(url:url)
        let report:[String:Any]=["verified":true,"configurationVerified":CommandLine.arguments.count==5,"printer":package.printer,"filaments":package.filaments.count,"layers":model.layers,"supportPaths":model.parts.filter(\.isSupport).count,"gcodeBytes":try Data(contentsOf:gcode).count,"sha256":package.sha256]
        print(String(decoding:try JSONSerialization.data(withJSONObject:report,options:.sortedKeys),as:UTF8.self))
    }
}
