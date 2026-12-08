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
        var cursor = data.u32(end + 16), total = 0
        let count = data.u16(end + 10)
        guard count < 20000 else { throw ViewerError.invalid("Zu viele Dateien im Archiv.") }
        for _ in 0..<count {
            guard cursor >= 0, cursor + 46 <= data.count, data.u32(cursor) == 0x02014b50 else { throw ViewerError.invalid("Beschädigtes ZIP-Verzeichnis.") }
            let length = data.u16(cursor + 28), extra = data.u16(cursor + 30), comment = data.u16(cursor + 32)
            guard cursor + 46 + length + extra + comment <= data.count, data.u16(cursor + 8) & 1 == 0 else { throw ViewerError.invalid("Verschlüsselte oder beschädigte Archive werden nicht unterstützt.") }
            let size = data.u32(cursor + 24); total += size
            guard size <= 256 * 1024 * 1024, total <= 768 * 1024 * 1024 else { throw ViewerError.invalid("Das entpackte Archiv ist zu groß (maximal 768 MB).") }
            let name = String(decoding: data[(cursor + 46)..<(cursor + 46 + length)], as: UTF8.self)
            let key=Self.clean(name)
            guard entries[key] == nil else {throw ViewerError.invalid("Das Archiv enthält mehrdeutige doppelte Dateieinträge.")}
            entries[key] = Entry(offset: data.u32(cursor + 42), compressed: data.u32(cursor + 20), size: size, method: data.u16(cursor + 10), crc: data.u32(cursor + 16))
            cursor += 46 + length + extra + comment
        }
    }
    static func clean(_ path: String) -> String { path.replacingOccurrences(of: "\\", with: "/").trimmingCharacters(in: CharacterSet(charactersIn: "/")) }
    func read(_ path: String) throws -> Data {
        guard let e = entries[Self.clean(path)] else { throw ViewerError.invalid("Datei im Archiv fehlt: \(path)") }
        guard e.offset >= 0, e.offset + 30 <= data.count, data.u32(e.offset) == 0x04034b50 else { throw ViewerError.invalid("Beschädigter ZIP-Eintrag.") }
        let start = e.offset + 30 + data.u16(e.offset + 26) + data.u16(e.offset + 28)
        guard start + e.compressed <= data.count else { throw ViewerError.invalid("Unvollständiger ZIP-Eintrag.") }
        let input = data.subdata(in: start..<(start + e.compressed))
        var output: Data
        if e.method == 0 { output = input }
        else if e.method == 8 {
            output = Data(count: max(e.size, 1))
            var stream = z_stream()
            guard inflateInit2_(&stream, -MAX_WBITS, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else { throw ViewerError.invalid("ZIP-Dekomprimierung fehlgeschlagen.") }
            defer { inflateEnd(&stream) }
            let status: Int32 = output.withUnsafeMutableBytes { dst in
                input.withUnsafeBytes { src in
                    stream.next_in = UnsafeMutablePointer(mutating: src.bindMemory(to: Bytef.self).baseAddress)
                    stream.avail_in = uInt(input.count)
                    stream.next_out = dst.bindMemory(to: Bytef.self).baseAddress
                    stream.avail_out = uInt(max(e.size, 1))
                    return inflate(&stream, Z_FINISH)
                }
            }
            guard status == Z_STREAM_END, stream.total_out == e.size else { throw ViewerError.invalid("Der ZIP-Inhalt ist beschädigt.") }
            output.count = e.size
        } else { throw ViewerError.invalid("Diese ZIP-Kompression wird nicht unterstützt.") }
        let checksum = output.withUnsafeBytes { crc32(0, $0.bindMemory(to: Bytef.self).baseAddress, uInt(output.count)) }
        guard output.count == e.size, Int(checksum) == e.crc else { throw ViewerError.invalid("Die ZIP-Prüfsumme stimmt nicht.") }
        return output
    }
}
