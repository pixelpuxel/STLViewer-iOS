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
    @Published var generatedPrintPlate=1
    @Published private(set) var locatingOriginal=false
    private var savedOriginalModel:URL?
    private(set) var originalSlicePlate=0
    var reslicingSource:URL? {if canSlice,let source,FileManager.default.fileExists(atPath:source.path) {return source};return savedOriginalModel.flatMap {FileManager.default.fileExists(atPath:$0.path) ? $0:nil}}
    /// Legacy imported jobs may have lost their original link. Only bind a
    /// library project whose actual G-code, machine and nozzles match exactly.
    func resolveReslicingSource() async ->URL? {
        if let source=reslicingSource {return source}
        guard !busy,let current=source else {return nil}
        let package=generatedPrintPackage ?? (["3mf","zip"].contains(current.pathExtension.lowercased()) ? current:nil)
        guard let package else {return nil}
        let platePath=plate=="Modell" ? plates.first:plate
        let name=platePath.map {($0 as NSString).lastPathComponent} ?? ""
        let selectedPlate=name.hasPrefix("plate_") && name.hasSuffix(".gcode") ? Int(name.dropFirst(6).dropLast(6)):nil
        let jobPlate=generatedPrintPackage != nil ? generatedPrintPlate:(selectedPlate ?? 1)
        let candidates=Array(recent.filter {$0 != package && $0 != current && ["3mf","zip"].contains($0.pathExtension.lowercased())}.prefix(24))
        let token=generation
        busy=true;locatingOriginal=true
        defer {if generation==token {busy=false};locatingOriginal=false}
        let recovered=await Task.detached(priority:.userInitiated) {() ->URL? in
            guard let job=try? BambuPrintPackage.read(package,plate:jobPlate) else {return nil}
            var matches:[String:URL]=[:],readBytes=0
            for candidate in candidates {
                if Task.isCancelled {return nil}
                guard let size=try? candidate.resourceValues(forKeys:[.fileSizeKey]).fileSize,size<=256*1024*1024 else {continue}
                readBytes+=size;if readBytes>512*1024*1024 {break}
                let match:(String,URL)?=try? autoreleasepool {
                    let plan=try BambuPrintPackage.read(candidate,plate:job.plate)
                    guard plan.gcodeSHA256==job.gcodeSHA256,plan.printer==job.printer,plan.nozzles==job.nozzles else {return nil}
                    let model=try ModelLoader.load(url:candidate)
                    guard model.format=="3MF",model.triangleCount>0 else {return nil}
                    return (plan.sha256,candidate)
                }
                if let match {matches[match.0]=match.1;if matches.count>1 {return nil}}
            }
            return matches.values.first
        }.value
        guard generation==token else {return nil}
        if let recovered {savedOriginalModel=recovered;originalSlicePlate=max(0,jobPlate-1)}
        return recovered
    }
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
    func reopen(_ url:URL,onOpened:((URL)->Void)?=nil) {
        let siblings=(try? FileManager.default.contentsOfDirectory(at:url.deletingLastPathComponent(),includingPropertiesForKeys:nil)) ?? []
        open([url]+siblings.filter {ImportFileName.companionExtensions.contains($0.pathExtension.lowercased())},persist:false,onOpened:onOpened)
    }

    func open(_ urls:[URL], persist:Bool=true,onOpened:((URL)->Void)?=nil) {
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
                generatedGCode=nil;generatedPrintPackage=nil;generatedPrintConfiguration=nil;generatedPrintPlate=1;savedOriginalModel=nil;originalSlicePlate=0;source=saved;model=prepared.0;original=prepared.0;layer=Double(prepared.0.layers);plate="Modell";showSupports=true
                if let transport=try SavedPrintTransport.restore(for:saved) {generatedGCode=transport.gcode;generatedPrintPackage=transport.package;generatedPrintConfiguration=transport.configuration;generatedPrintPlate=transport.plate;savedOriginalModel=transport.originalModel;originalSlicePlate=transport.sourcePlate;plate="Lokal geslict"}
                refresh();busy=false;onOpened?(saved)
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
                var model=try GCodeReader.readArchive(archive,path:path)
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
    func acceptSlice(_ url:URL,package:URL?=nil,configuration:URL?=nil,from originalSource:URL,sourcePlate:Int=0) async throws {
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
                        try SavedPrintTransport.save(gcode:target,package:packageTarget,configuration:configurationTarget,originalSource:originalSource,sourcePlate:sourcePlate)
                    }
                }
                return try ModelLoader.load(url:target)
            }
            catch {try? FileManager.default.removeItem(at:folder);throw error}
        }.value
        refresh()
        guard source == originalSource else {return}
        generatedGCode=target;generatedPrintPackage=packageTarget;generatedPrintConfiguration=configurationTarget;generatedPrintPlate=1;originalSlicePlate=sourcePlate
        if let configurationTarget {savedOriginalModel=configurationTarget.deletingLastPathComponent().appendingPathComponent("source").appendingPathComponent(originalSource.lastPathComponent)}
        model=loaded;plate="Lokal geslict";layer=Double(loaded.layers);showSupports=true
    }
    var canPreparePrintTransport:Bool {
        !busy && plate != "Lokal geslict" && model?.format=="G-CODE" && ["3mf","zip"].contains(source?.pathExtension.lowercased() ?? "")
    }
    func prepareImportedPrintTransport() async {
        guard canPreparePrintTransport,let source else {return}
        let path=plate=="Modell" ? plates.first:plate
        guard let path,let name=path.split(separator:"/").last,name.hasPrefix("plate_"),name.hasSuffix(".gcode"),
              let index=Int(name.dropFirst(6).dropLast(6)),(1...1000).contains(index) else {error="Die geslicte Druckplatte ist nicht eindeutig zugeordnet.";return}
        busy=true;error=nil;let token=UUID();generation=token
        let originalForReslicing=canSlice ? source:nil
        let folder=library.appendingPathComponent(UUID().uuidString,isDirectory:true)
        do {
            let prepared=try await Task.detached(priority:.userInitiated) {() throws ->(BambuTransportBuilder.Output,LoadedModel,URL?) in
                do {
                    let output=try BambuTransportBuilder.prepare(source:source,plate:index,directory:folder)
                    try SavedPrintTransport.save(gcode:output.gcode,package:output.package,configuration:output.configuration,plate:index,originalSource:originalForReslicing,sourcePlate:max(0,index-1))
                    let retained=originalForReslicing.map {output.configuration.deletingLastPathComponent().appendingPathComponent("source").appendingPathComponent($0.lastPathComponent)}
                    return (output,try ModelLoader.load(url:output.gcode),retained)
                } catch {try? FileManager.default.removeItem(at:folder);throw error}
            }.value
            refresh();guard generation==token else {return}
            generatedGCode=prepared.0.gcode;generatedPrintPackage=prepared.0.package;generatedPrintConfiguration=prepared.0.configuration;generatedPrintPlate=index;savedOriginalModel=prepared.2;originalSlicePlate=max(0,index-1)
            model=prepared.1;plate="Lokal geslict";layer=Double(prepared.1.layers);showSupports=true;busy=false
        } catch {guard generation==token else {return};self.error=error.localizedDescription;busy=false}
    }
    var plates:[String] {original?.plates ?? []}
    var canSlice:Bool {source != nil && ["STL","OBJ","3MF"].contains(original?.format ?? "")}
    func demo() {if let url=Bundle.main.url(forResource:"Cyber-Knoten",withExtension:"obj",subdirectory:"Samples") {open([url],persist:false)}}
}



/// Private companion paths survive reopening a locally sliced library item.
/// Every restore validates the actual package/G-code/configuration relationship.
struct SavedPrintTransport:Codable {
    let gcode:String,package:String,configuration:String
    let plate:Int?
    let originalModel:String?,originalSHA256:String?,sourcePlate:Int?
    static func save(gcode:URL,package:URL,configuration:URL,plate:Int=1,originalSource:URL?=nil,sourcePlate:Int=0) throws {
        var originalName:String?,originalHash:String?
        if let originalSource,["stl","obj","3mf","zip"].contains(originalSource.pathExtension.lowercased()) {
            let folder=configuration.deletingLastPathComponent().appendingPathComponent("source",isDirectory:true)
            let bytes=try Data(contentsOf:originalSource,options:.mappedIfSafe)
            guard bytes.count<=256*1024*1024 else {throw ViewerError.invalid("Das Ausgangsmodell ist zu groß zum Aufbewahren.")}
            try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
            try LocalStorageBudget.check(at:folder,bytes:Int64(bytes.count)+16*1024*1024)
            try bytes.write(to:folder.appendingPathComponent(originalSource.lastPathComponent),options:.atomic)
            originalName=originalSource.lastPathComponent;originalHash=BambuPrintPackage.digest(bytes)
        }
        let record=Self(gcode:gcode.lastPathComponent,package:package.lastPathComponent,configuration:configuration.lastPathComponent,plate:plate,originalModel:originalName,originalSHA256:originalHash,sourcePlate:sourcePlate)
        try JSONEncoder().encode(record).write(to:configuration.deletingLastPathComponent().appendingPathComponent("paths.json"),options:.atomic)
    }
    static func restore(for source:URL) throws ->(gcode:URL,package:URL,configuration:URL,plate:Int,originalModel:URL?,sourcePlate:Int)? {
        let folder=source.deletingLastPathComponent(),transport=folder.appendingPathComponent(".transport")
        let index=transport.appendingPathComponent("paths.json")
        let record:Self
        if FileManager.default.fileExists(atPath:index.path) {
            let data=try Data(contentsOf:index);guard data.count<16*1024 else {throw ViewerError.invalid("Die gespeicherte Druckzuordnung ist beschädigt.")}
            record=try JSONDecoder().decode(Self.self,from:data)
        } else {
            let files=(try? FileManager.default.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil)) ?? []
            let configs=(try? FileManager.default.contentsOfDirectory(at:transport,includingPropertiesForKeys:nil))?.filter {$0.pathExtension.lowercased()=="3mf"} ?? []
            let packages=files.filter {$0.pathExtension.lowercased()=="3mf"},codes=files.filter {$0.pathExtension.lowercased()=="gcode"}
            guard configs.count==1,packages.count==1,codes.count==1 else {return nil}
            record=Self(gcode:codes[0].lastPathComponent,package:packages[0].lastPathComponent,configuration:configs[0].lastPathComponent,plate:1,originalModel:nil,originalSHA256:nil,sourcePlate:nil)
        }
        guard [record.gcode,record.package].contains(source.lastPathComponent) else {return nil}
        guard ([record.gcode,record.package,record.configuration]+[record.originalModel].compactMap {$0}).allSatisfy({!$0.isEmpty && !$0.contains("/") && !$0.contains("\\") && $0 != "." && $0 != ".."}) else {throw ViewerError.invalid("Die gespeicherte Druckzuordnung ist ungültig.")}
        let gcode=folder.appendingPathComponent(record.gcode),package=folder.appendingPathComponent(record.package),config=transport.appendingPathComponent(record.configuration)
        guard [gcode,package].allSatisfy({$0.resolvingSymlinksInPath().deletingLastPathComponent()==folder.resolvingSymlinksInPath()}),config.resolvingSymlinksInPath().deletingLastPathComponent()==transport.resolvingSymlinksInPath() else {throw ViewerError.invalid("Die gespeicherten Druckdateien liegen außerhalb ihrer Bibliothek.")}
        let plan=try BambuPrintPackage.read(package,plate:record.plate ?? 1,expectedGCode:gcode);try plan.validateConfiguration(config)
        var original:URL?
        if let name=record.originalModel,let hash=record.originalSHA256 {
            let base=transport.appendingPathComponent("source"),url=base.appendingPathComponent(name)
            if url.resolvingSymlinksInPath().deletingLastPathComponent()==base.resolvingSymlinksInPath(),
               let size=try? url.resourceValues(forKeys:[.fileSizeKey]).fileSize,size<=256*1024*1024,
               let bytes=try? Data(contentsOf:url,options:.mappedIfSafe),BambuPrintPackage.digest(bytes)==hash {original=url}
        }
        return (gcode,package,config,record.plate ?? 1,original,max(0,record.sourcePlate ?? 0))
    }
}
