import Foundation

/// Durable, local handoff between the Share Extension and the containing app.
/// A link carries only a random batch ID, never document contents or paths.
enum SharedImportInbox {
    static let groupIdentifier = "group.info.schreiber.stlviewer"
    static let scheme = "stlviewer"
    static let extensions: Set<String> = ["stl", "obj", "3mf", "gcode", "gco", "g", "zip"]
    static let maximumBytes = 30 * 1024 * 1024
    private struct Manifest: Codable {
        let primary: String
        let files: [String]
    }
    private static func base(_ override: URL?) throws -> URL {
        if let override { return override }
        guard let root = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupIdentifier) else {
            throw ViewerError.invalid("Der gemeinsame Dateieingang ist nicht verfügbar.")
        }
        return root
    }
    static func link(for id: UUID) -> URL {
        var components = URLComponents()
        components.scheme = scheme; components.host = "import"
        components.queryItems = [URLQueryItem(name: "id", value: id.uuidString)]
        return components.url!
    }
    static func identifier(from url: URL) throws -> UUID {
        guard url.scheme == scheme, url.host == "import",
              let raw = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: {$0.name == "id"})?.value,
              let id = UUID(uuidString: raw) else {
            throw ViewerError.invalid("Dieser Import-Link ist ungültig.")
        }
        return id
    }
    private static func safeName(_ name: String) -> Bool {
        !name.isEmpty && name.lowercased() != "manifest.json" && name != "." && name != ".." && !name.hasPrefix(".") && !name.contains("/") && !name.contains("\\") && !name.contains("\0")
    }
    @discardableResult static func stage(files: [URL], primary: URL, root: URL? = nil) throws -> UUID {
        let fm = FileManager.default
        guard !files.isEmpty, files.count <= 100, files.contains(primary), extensions.contains(primary.pathExtension.lowercased()) else {
            throw ViewerError.invalid("Bitte STL, OBJ, 3MF oder G-Code teilen.")
        }
        let incoming = try base(root).appendingPathComponent("Incoming", isDirectory: true)
        try fm.createDirectory(at: incoming, withIntermediateDirectories: true)
        let id = UUID()
        let staging = incoming.appendingPathComponent("." + id.uuidString, isDirectory: true)
        try fm.createDirectory(at: staging, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: staging) }
        var total = 0; var names: Set<String> = []
        for file in files {
            let name = file.lastPathComponent
            let metadata = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
            guard safeName(name), names.insert(name.lowercased()).inserted, metadata.isRegularFile == true, metadata.isSymbolicLink != true else {
                throw ViewerError.invalid("Die Freigabe enthält ungültige oder doppelte Dateinamen.")
            }
            total += metadata.fileSize ?? maximumBytes + 1
            guard total <= maximumBytes else { throw ViewerError.invalid("Bitte Dateien über 30 MB direkt in STL Viewer über + öffnen.") }
            try fm.copyItem(at: file, to: staging.appendingPathComponent(name))
        }
        let manifest = Manifest(primary: primary.lastPathComponent, files: files.map(\.lastPathComponent))
        try JSONEncoder().encode(manifest).write(to: staging.appendingPathComponent("manifest.json"), options: .atomic)
        try fm.moveItem(at: staging, to: incoming.appendingPathComponent(id.uuidString, isDirectory: true))
        return id
    }
    /// Copy to the app's own Documents library before removing any shared input.
    /// Interrupted copies remain retryable, completed batch IDs are idempotent.
    static func receive(into library: URL, id: UUID? = nil, root: URL? = nil) throws -> [URL] {
        let fm = FileManager.default
        let incoming = try base(root).appendingPathComponent("Incoming", isDirectory: true)
        guard fm.fileExists(atPath: incoming.path) else { return [] }
        let candidates = try fm.contentsOfDirectory(at: incoming, includingPropertiesForKeys: [.creationDateKey], options: [.skipsHiddenFiles])
            .filter { UUID(uuidString: $0.lastPathComponent) != nil && (id == nil || $0.lastPathComponent == id!.uuidString) }
            .sorted { ((try? $0.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast) < ((try? $1.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast) }
        var imported: [URL] = []
        for batch in candidates {
            let data = try Data(contentsOf: batch.appendingPathComponent("manifest.json"))
            guard data.count < 64 * 1024 else { throw ViewerError.invalid("Ungültiger Dateieingang.") }
            let manifest = try JSONDecoder().decode(Manifest.self, from: data)
            guard !manifest.files.isEmpty, manifest.files.count <= 100, manifest.files.contains(manifest.primary),
                  extensions.contains((manifest.primary as NSString).pathExtension.lowercased()),
                  manifest.files.allSatisfy(safeName), Set(manifest.files.map {$0.lowercased()}).count == manifest.files.count else {
                throw ViewerError.invalid("Ungültiger Dateieingang.")
            }
            var total = 0
            for name in manifest.files {
                let metadata = try batch.appendingPathComponent(name).resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
                total += metadata.fileSize ?? maximumBytes + 1
                guard metadata.isRegularFile == true, metadata.isSymbolicLink != true, total <= maximumBytes else { throw ViewerError.invalid("Ungültige Datei im Eingang.") }
            }
            try fm.createDirectory(at: library, withIntermediateDirectories: true)
            let destination = library.appendingPathComponent(batch.lastPathComponent, isDirectory: true)
            if !fm.fileExists(atPath: destination.path) {
                let pending = library.appendingPathComponent("." + UUID().uuidString, isDirectory: true)
                defer { try? fm.removeItem(at: pending) }
                try fm.createDirectory(at: pending, withIntermediateDirectories: false)
                for name in manifest.files { try fm.copyItem(at: batch.appendingPathComponent(name), to: pending.appendingPathComponent(name)) }
                try fm.moveItem(at: pending, to: destination)
            }
            imported.append(destination.appendingPathComponent(manifest.primary))
            try fm.removeItem(at: batch)
        }
        return imported
    }
}
