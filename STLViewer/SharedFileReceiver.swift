import Foundation
import UniformTypeIdentifiers

/// Supports file-backed exports, file URLs and data-only senders (e.g. generated files).
enum SharedFileReceiver {
    static func receive(_ provider:NSItemProvider,into folder:URL) async throws -> URL {
        let types=provider.registeredTypeIdentifiers
        let supported=types.filter {type in UTType(type)?.preferredFilenameExtension.map {ImportFileName.modelExtensions.contains($0.lowercased())} == true}
        let dataTypes=types.filter {type in type != UTType.fileURL.identifier && type != UTType.url.identifier && UTType(type)?.conforms(to:.image) != true && (UTType(type)?.conforms(to:.data) == true || type.hasPrefix("dyn."))}
        let generic=dataTypes.filter {$0==UTType.data.identifier}
        let images=types.filter {UTType($0)?.conforms(to:.image) == true}
        let candidates=Array(NSOrderedSet(array:supported+generic+dataTypes+images).array.compactMap {$0 as? String})
        var lastError:Error?
        // A public.file-url item references the document; it is not the document bytes.
        if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            do {
                let source:URL=try await withCheckedThrowingContinuation {continuation in
                    provider.loadItem(forTypeIdentifier:UTType.fileURL.identifier,options:nil) {item,error in
                        if let url=item as? URL {continuation.resume(returning:url)}
                        else if let url=item as? NSURL {continuation.resume(returning:url as URL)}
                        else {continuation.resume(throwing:error ?? ViewerError.invalid("Keine lokale Datei in der Freigabe."))}
                    }
                }
                if source.isFileURL {return try copy(source,suggested:provider.suggestedName,typeExtension:nil,into:folder)}
            } catch {lastError=error}
        }
        for type in candidates {
            do {
                return try await withCheckedThrowingContinuation {continuation in
                    provider.loadFileRepresentation(forTypeIdentifier:type) {url,error in
                        do {
                            guard let url else {throw error ?? ViewerError.invalid("Keine Dateidarstellung in der Freigabe.")}
                            // Export URLs cease to be valid when the callback returns.
                            continuation.resume(returning:try copy(url,suggested:provider.suggestedName,typeExtension:UTType(type)?.preferredFilenameExtension,into:folder))
                        } catch {continuation.resume(throwing:error)}
                    }
                }
            } catch {lastError=error}
            do {
                let data:Data=try await withCheckedThrowingContinuation {continuation in
                    provider.loadDataRepresentation(forTypeIdentifier:type) {data,error in
                        if let data {continuation.resume(returning:data)}
                        else {continuation.resume(throwing:error ?? ViewerError.invalid("Keine Dateidaten in der Freigabe."))}
                    }
                }
                guard data.count<=SharedImportInbox.maximumBytes else {throw ViewerError.invalid("Bitte Dateien über 30 MB direkt in STL Viewer über + öffnen.")}
                guard let name=ImportFileName.resolve(suggested:provider.suggestedName,temporary:nil,typeExtension:UTType(type)?.preferredFilenameExtension,prefix:data,totalBytes:data.count) else {throw ViewerError.invalid("Die Freigabe enthält keine erkennbare Modelldatei.")}
                let destination=try target(name,in:folder)
                try data.write(to:destination,options:.atomic);return destination
            } catch {lastError=error}
        }
        if let lastError {throw lastError}
        throw ViewerError.invalid("Bitte die heruntergeladene STL-, OBJ-, ZIP-, 3MF- oder G-Code-Datei teilen. Ein Chat- oder Download-Link allein ist keine lokale Datei.")
    }
    private static func target(_ name:String,in folder:URL) throws -> URL {
        let target=folder.appendingPathComponent(name)
        guard !FileManager.default.fileExists(atPath:target.path) else {throw ViewerError.invalid("Die Freigabe enthält doppelte Dateinamen. Bitte die Dateien als ZIP teilen.")}
        return target
    }
    private static func copy(_ source:URL,suggested:String?,typeExtension:String?,into folder:URL) throws -> URL {
        let scoped=source.startAccessingSecurityScopedResource();defer {if scoped {source.stopAccessingSecurityScopedResource()}}
        let values=try source.resourceValues(forKeys:[.fileSizeKey,.isRegularFileKey])
        let size=values.fileSize ?? SharedImportInbox.maximumBytes+1
        guard values.isRegularFile==true,size<=SharedImportInbox.maximumBytes else {throw ViewerError.invalid("Bitte Dateien über 30 MB direkt in STL Viewer über + öffnen.")}
        let handle=try FileHandle(forReadingFrom:source);defer {try? handle.close()}
        let prefix=try handle.read(upToCount:64*1024) ?? Data()
        guard let name=ImportFileName.resolve(suggested:suggested,temporary:source.lastPathComponent,typeExtension:typeExtension,prefix:prefix,totalBytes:size) else {throw ViewerError.invalid("Bitte eine STL-, OBJ-, ZIP-, 3MF- oder G-Code-Datei teilen.")}
        let destination=try target(name,in:folder)
        try FileManager.default.copyItem(at:source,to:destination)
        return destination
    }
}
