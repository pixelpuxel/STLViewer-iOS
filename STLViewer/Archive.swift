import Foundation

enum ViewerError: LocalizedError {
    case invalid(String)
    var errorDescription: String? { if case .invalid(let text) = self { return text }; return nil }
}

extension Data {
    func u16(_ offset: Int) -> Int { Int(self[offset]) | Int(self[offset + 1]) << 8 }
    func u32(_ offset: Int) -> Int { u16(offset) | u16(offset + 2) << 16 }
    func float(_ offset: Int) -> Float { Float(bitPattern: UInt32(u32(offset))) }
}

/// ZIP central-directory reader. No files are extracted to paths supplied by the archive.
struct ModelArchive {
    struct Entry { let offset: Int; let compressed: Int; let size: Int; let method: Int; let crc: Int }
    let data: Data
    var entries: [String: Entry] = [:]
    init(data: Data) throws {
        self.data = data
        guard data.count >= 22 else { throw ViewerError.invalid("Das ZIP-/3MF-Archiv ist unvollständig.") }
        let lower = max(0, data.count - 65557)
        guard let end = stride(from: data.count - 22, through: lower, by: -1).first(where: { data.u32($0) == 0x06054b50 && $0 + 22 + data.u16($0 + 20) == data.count }) else { throw ViewerError.invalid("Kein gültiges ZIP-/3MF-Archiv.") }
        guard data.u16(end + 4) == 0, data.u16(end + 6) == 0 else { throw ViewerError.invalid("Mehrteilige ZIP-Archive werden nicht unterstützt.") }
        var cursor = data.u32(end + 16)
        let count = data.u16(end + 10)
        guard count < 20000 else { throw ViewerError.invalid("Zu viele Dateien im Archiv.") }
        for _ in 0..<count {
            guard cursor >= 0, cursor + 46 <= data.count, data.u32(cursor) == 0x02014b50 else { throw ViewerError.invalid("Beschädigtes ZIP-Verzeichnis.") }
            let length = data.u16(cursor + 28), extra = data.u16(cursor + 30), comment = data.u16(cursor + 32)
            guard cursor + 46 + length + extra + comment <= data.count, data.u16(cursor + 8) & 1 == 0 else { throw ViewerError.invalid("Verschlüsselte oder beschädigte Archive werden nicht unterstützt.") }
            let size = data.u32(cursor + 24)
            let name = String(decoding: data[(cursor + 46)..<(cursor + 46 + length)], as: UTF8.self)
            let key=Self.clean(name)
            guard entries[key] == nil else {throw ViewerError.invalid("Das Archiv enthält mehrdeutige doppelte Dateieinträge.")}
            entries[key] = Entry(offset: data.u32(cursor + 42), compressed: data.u32(cursor + 20), size: size, method: data.u16(cursor + 10), crc: data.u32(cursor + 16))
            cursor += 46 + length + extra + comment
        }
    }
    static func clean(_ path: String) -> String { path.replacingOccurrences(of: "\\", with: "/").trimmingCharacters(in: CharacterSet(charactersIn: "/")) }
    static let memoryReadLimit = 256 * 1024 * 1024
    static let streamedReadLimit = 2 * 1024 * 1024 * 1024
    private func consume(_ path:String,maximumBytes:Int,write:(UnsafeRawBufferPointer)throws->Void) throws {
        guard let e=entries[Self.clean(path)] else {throw ViewerError.invalid("Datei im Archiv fehlt: \(path)")}
        guard e.size<=maximumBytes else {throw ViewerError.invalid("Der benötigte Archiveintrag \((path as NSString).lastPathComponent) ist entpackt zu groß (\((e.size+1048575)/1048576) MB; Grenze für diesen Inhalt: \(maximumBytes/1048576) MB).")}
        guard e.offset>=0,e.offset+30<=data.count,data.u32(e.offset)==0x04034b50 else {throw ViewerError.invalid("Beschädigter ZIP-Eintrag.")}
        let start=e.offset+30+data.u16(e.offset+26)+data.u16(e.offset+28)
        guard start+e.compressed<=data.count else {throw ViewerError.invalid("Unvollständiger ZIP-Eintrag.")}
        var checksum:uLong=0,total=0
        func emit(_ bytes:UnsafeRawBufferPointer) throws {
            guard total+bytes.count<=e.size,total+bytes.count<=maximumBytes else {throw ViewerError.invalid("Der ZIP-Inhalt überschreitet seine angegebene Größe.")}
            checksum=crc32(checksum,bytes.bindMemory(to:Bytef.self).baseAddress,uInt(bytes.count));total+=bytes.count
            try write(bytes)
        }
        try data.withUnsafeBytes { (bytes:UnsafeRawBufferPointer) in
            if e.method==0 {
                guard e.compressed==e.size else {throw ViewerError.invalid("Der ZIP-Inhalt ist beschädigt.")}
                for offset in stride(from:0,to:e.size,by:65536) {try emit(UnsafeRawBufferPointer(rebasing:bytes[(start+offset)..<(start+min(e.size,offset+65536))]))}
            } else if e.method==8 {
                var stream=z_stream()
                guard inflateInit2_(&stream,-MAX_WBITS,ZLIB_VERSION,Int32(MemoryLayout<z_stream>.size))==Z_OK else {throw ViewerError.invalid("ZIP-Dekomprimierung fehlgeschlagen.")}
                defer {inflateEnd(&stream)}
                stream.next_in=UnsafeMutablePointer(mutating:bytes.bindMemory(to:Bytef.self).baseAddress!.advanced(by:start));stream.avail_in=uInt(e.compressed)
                var buffer=[UInt8](repeating:0,count:65536)
                while true {
                    let status=try buffer.withUnsafeMutableBytes { destination ->Int32 in
                        stream.next_out=destination.bindMemory(to:Bytef.self).baseAddress;stream.avail_out=65536
                        let result=inflate(&stream,Z_NO_FLUSH)
                        guard result==Z_OK || result==Z_STREAM_END else {throw ViewerError.invalid("Der ZIP-Inhalt ist beschädigt.")}
                        try emit(UnsafeRawBufferPointer(rebasing:destination[..<(65536-Int(stream.avail_out))]))
                        return result
                    }
                    if status==Z_STREAM_END {break}
                }
                guard Int(stream.total_in)==e.compressed else {throw ViewerError.invalid("Der ZIP-Inhalt enthält unerwartete Zusatzdaten.")}
            } else {throw ViewerError.invalid("Diese ZIP-Kompression wird nicht unterstützt.")}
        }
        guard total==e.size,Int(checksum)==e.crc else {throw ViewerError.invalid("Die ZIP-Prüfsumme stimmt nicht.")}
    }
    func read(_ path:String) throws ->Data {
        var output=Data()
        try consume(path,maximumBytes:Self.memoryReadLimit) {output.append(contentsOf:$0)}
        return output
    }
    /// Only requested XML is inflated, in bounded chunks, into an owned temporary
    /// file. Unused plates, images and G-code never count against a RAM budget.
    func withReadStream<T>(_ path:String,body:(InputStream)throws->T) throws ->T {
        guard let entry=entries[Self.clean(path)] else {throw ViewerError.invalid("Datei im Archiv fehlt: \(path)")}
        guard entry.size<=Self.streamedReadLimit else {throw ViewerError.invalid("Die benötigten Modelldaten sind entpackt größer als 2 GB.")}
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent("STLViewer-XML-"+UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        defer {try? FileManager.default.removeItem(at:folder)}
        try LocalStorageBudget.check(at:folder,bytes:Int64(entry.size)+16*1024*1024)
        let url=folder.appendingPathComponent("model.xml")
        guard FileManager.default.createFile(atPath:url.path,contents:nil) else {throw ViewerError.invalid("Temporäre Modelldatei konnte nicht angelegt werden.")}
        let handle=try FileHandle(forWritingTo:url)
        do {try consume(path,maximumBytes:Self.streamedReadLimit) {try handle.write(contentsOf:Data($0))};try handle.close()}
        catch {try? handle.close();throw error}
        guard let stream=InputStream(url:url) else {throw ViewerError.invalid("Die Modelldaten konnten nicht gelesen werden.")}
        defer {stream.close()}
        return try body(stream)
    }
}

enum LocalStorageBudget {
    static func check(at directory:URL,bytes:Int64) throws {
        let values=try directory.resourceValues(forKeys:[.volumeAvailableCapacityForImportantUsageKey,.volumeAvailableCapacityKey])
        let available=values.volumeAvailableCapacityForImportantUsage ?? values.volumeAvailableCapacity.map(Int64.init)
        if let available,available<bytes {throw ViewerError.invalid("Nicht genügend freier Speicher für die Dateiverarbeitung. Bitte Speicher auf diesem Gerät freigeben.")}
    }
}
