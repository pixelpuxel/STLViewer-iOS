import Foundation
import Combine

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
    @Published var generatedPrintPackage:URL?
    @Published var generatedPrintConfiguration:URL?
    private var original:LoadedModel?
    private var generation=UUID()
    private var receivingShare=false
    private let library:URL
    init(library:URL?=nil) {
        self.library=library ?? FileManager.default.urls(for:.documentDirectory,in:.userDomainMask)[0].appendingPathComponent("Modelle",isDirectory:true)
        refresh()
    }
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
                generatedGCode=nil;generatedPrintPackage=nil;generatedPrintConfiguration=nil;source=saved;model=prepared.0;original=prepared.0;layer=Double(prepared.0.layers);plate="Modell";showSupports=true;refresh();busy=false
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
    func acceptSlice(_ url:URL,package:URL?=nil,configuration:URL?=nil,from originalSource:URL) async throws {
        guard configuration==nil || package != nil else {throw ViewerError.invalid("Das Druckpaket für diese Transportkonfiguration fehlt.")}
        let folder=library.appendingPathComponent(UUID().uuidString,isDirectory:true)
        let target=folder.appendingPathComponent(url.lastPathComponent)
        let packageTarget=package.map {folder.appendingPathComponent($0.lastPathComponent)}
        let configurationTarget=configuration.map {folder.appendingPathComponent(".transport",isDirectory:true).appendingPathComponent($0.lastPathComponent)}
        let loaded=try await Task.detached(priority:.userInitiated) {
            try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
            do {
                try FileManager.default.copyItem(at:url,to:target)
                if let package,let packageTarget {
                    try FileManager.default.copyItem(at:package,to:packageTarget)
                    let plan=try BambuPrintPackage.read(packageTarget,expectedGCode:target)
                    if let configuration,let configurationTarget {
                        try FileManager.default.createDirectory(at:configurationTarget.deletingLastPathComponent(),withIntermediateDirectories:true)
                        try FileManager.default.copyItem(at:configuration,to:configurationTarget)
                        try plan.validateConfiguration(configurationTarget)
                    }
                }
                return try ModelLoader.load(url:target)
            }
            catch {try? FileManager.default.removeItem(at:folder);throw error}
        }.value
        refresh()
        guard source == originalSource else {return}
        generatedGCode=target;generatedPrintPackage=packageTarget;generatedPrintConfiguration=configurationTarget;model=loaded;plate="Lokal geslict";layer=Double(loaded.layers);showSupports=true
    }
    var plates:[String] {original?.plates ?? []}
    var canSlice:Bool {source != nil && ["STL","OBJ","3MF"].contains(original?.format ?? "")}
    func demo() {if let url=Bundle.main.url(forResource:"Cyber-Knoten",withExtension:"obj",subdirectory:"Samples") {open([url],persist:false)}}
}

