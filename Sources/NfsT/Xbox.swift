import CryptoKit
import Foundation

struct EmulatorSystem: Identifiable, Hashable {
    let id: String   // nombre de carpeta
    let name: String
    let formats: String

    static let all: [EmulatorSystem] = [
        .init(id: "nes", name: "NES", formats: ".nes"),
        .init(id: "snes", name: "Super Nintendo", formats: ".sfc .smc"),
        .init(id: "n64", name: "Nintendo 64", formats: ".z64 .n64 .v64"),
        .init(id: "gb", name: "Game Boy", formats: ".gb"),
        .init(id: "gbc", name: "Game Boy Color", formats: ".gbc"),
        .init(id: "gba", name: "Game Boy Advance", formats: ".gba"),
        .init(id: "nds", name: "Nintendo DS", formats: ".nds"),
        .init(id: "genesis", name: "Mega Drive / Genesis", formats: ".md .gen"),
        .init(id: "mastersystem", name: "Master System", formats: ".sms"),
        .init(id: "saturn", name: "Sega Saturn", formats: ".chd .cue"),
        .init(id: "dreamcast", name: "Dreamcast", formats: ".chd .gdi .cdi"),
        .init(id: "psx", name: "PlayStation", formats: ".chd .cue .pbp"),
        .init(id: "ps2", name: "PlayStation 2", formats: ".chd .iso"),
        .init(id: "psp", name: "PSP", formats: ".iso .cso .pbp"),
        .init(id: "gc", name: "GameCube", formats: ".rvz .iso"),
        .init(id: "wii", name: "Wii", formats: ".rvz .wbfs"),
        .init(id: "arcade", name: "Arcade", formats: ".zip"),
    ]
}

enum XboxPrep {
    static func createStructure(root: URL, systems: [EmulatorSystem]) throws {
        let fm = FileManager.default
        let folders = systems.map { "roms/\($0.id)" } + ["bios", "saves", "states"]
        for folder in folders {
            try fm.createDirectory(at: root.appendingPathComponent(folder), withIntermediateDirectories: true)
        }
        let list = systems.map { "  roms/\($0.id)  -  \($0.name)  (\($0.formats))" }.joined(separator: "\n")
        let readme = String(localized: """
        USB preparada con NfsT para emuladores en Xbox (Dev Mode)

        roms/<sistema>  Tus juegos (usa copias de juegos que te pertenezcan)
        bios/           BIOS volcadas de tus propias consolas
        saves/ states/  Partidas guardadas
        """) + "\n\n" + list + "\n"
        try readme.write(to: root.appendingPathComponent("LEEME-XBOX.txt"), atomically: true, encoding: .utf8)
        // Evita que Spotlight indexe la USB.
        fm.createFile(atPath: root.appendingPathComponent(".metadata_never_index").path, contents: nil)
    }

    static func isJunk(_ name: String) -> Bool { name.hasPrefix("._") || name == ".DS_Store" }

    static func size(_ url: URL) -> Int64 {
        Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
    }

    /// Lista (origen, destino) de todos los archivos, recorriendo carpetas.
    static func plan(_ sources: [URL], into dir: URL) throws -> [(URL, URL)] {
        let fm = FileManager.default
        var result: [(URL, URL)] = []
        for source in sources {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: source.path, isDirectory: &isDir), !isJunk(source.lastPathComponent) else { continue }
            let target = dir.appendingPathComponent(source.lastPathComponent)
            if isDir.boolValue {
                let children = try fm.contentsOfDirectory(at: source, includingPropertiesForKeys: nil)
                result += try plan(children, into: target)
            } else {
                result.append((source, target))
            }
        }
        return result
    }

    struct Copied: Sendable {
        let target: URL
        let sha256: String
    }

    private static let chunkSize = 4 << 20

    static func sha256(_ url: URL, uncached: Bool = false, onBytes: (Int) -> Void = { _ in }) throws -> String {
        let input = try FileHandle(forReadingFrom: url)
        defer { try? input.close() }
        // Pide leer desde el dispositivo en vez de la caché de macOS.
        if uncached { _ = fcntl(input.fileDescriptor, F_NOCACHE, 1) }
        var hasher = SHA256()
        while true {
            try Task.checkCancellation()
            let count: Int = try autoreleasepool {
                guard let chunk = try input.read(upToCount: chunkSize), !chunk.isEmpty else { return 0 }
                hasher.update(data: chunk)
                return chunk.count
            }
            if count == 0 { break }
            onBytes(count)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// Copia solo el contenido (sin atributos extendidos, así no aparecen archivos "._").
    /// Escribe en un temporal y renombra, para no dejar archivos a medias.
    @discardableResult
    static func copy(_ files: [(URL, URL)], progress: @escaping @Sendable (Double, String) -> Void) async throws -> [Copied] {
        let fm = FileManager.default
        let total = max(files.reduce(Int64(0)) { $0 + size($1.0) }, 1)
        var done: Int64 = 0
        var copied: [Copied] = []
        for (source, target) in files {
            try Task.checkCancellation()
            let name = source.lastPathComponent
            if fm.fileExists(atPath: target.path), size(target) == size(source) {
                let hash = try sha256(source)
                if try sha256(target) == hash {
                    done += size(source)
                    copied.append(Copied(target: target, sha256: hash))
                    progress(Double(done) / Double(total), name)
                    continue
                }
            }
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            let temp = target.deletingLastPathComponent().appendingPathComponent(".nfst-parcial")
            try? fm.removeItem(at: temp)
            guard fm.createFile(atPath: temp.path, contents: nil) else {
                throw ShellError(message: String(localized: "No se puede escribir en \(target.deletingLastPathComponent().path)"))
            }
            do {
                let input = try FileHandle(forReadingFrom: source)
                let output = try FileHandle(forWritingTo: temp)
                defer { try? input.close(); try? output.close() }
                var hasher = SHA256()
                while true {
                    try Task.checkCancellation()
                    let count: Int = try autoreleasepool {
                        guard let chunk = try input.read(upToCount: chunkSize), !chunk.isEmpty else { return 0 }
                        try output.write(contentsOf: chunk)
                        hasher.update(data: chunk)
                        return chunk.count
                    }
                    if count == 0 { break }
                    done += Int64(count)
                    progress(Double(done) / Double(total), name)
                }
                try output.synchronize()
                if fm.fileExists(atPath: target.path) { try fm.removeItem(at: target) }
                try fm.moveItem(at: temp, to: target)
                copied.append(Copied(target: target, sha256: hasher.finalize().map { String(format: "%02x", $0) }.joined()))
            } catch {
                try? fm.removeItem(at: temp)
                throw error
            }
        }
        return copied
    }

    /// Relee cada archivo de la USB y compara su SHA-256.
    static func verify(_ files: [Copied], progress: @escaping @Sendable (Double, String) -> Void) async throws {
        let total = max(files.reduce(Int64(0)) { $0 + size($1.target) }, 1)
        var done: Int64 = 0
        for file in files {
            let name = file.target.lastPathComponent
            let hash = try sha256(file.target, uncached: true) {
                done += Int64($0)
                progress(Double(done) / Double(total), name)
            }
            if hash != file.sha256 {
                throw ShellError(message: String(localized: "La verificación falló en \(name). La USB podría estar dañada."))
            }
        }
    }

    /// Borra los archivos "._*" y ".DS_Store" que macOS deja en la USB.
    /// Se usa find porque FileManager oculta los "._*" en exFAT/FAT32.
    static func clean(root: URL) async throws -> Int {
        let args = [root.path, "-xdev",
                    "(", "-name", ".Trashes", "-o", "-name", ".Spotlight-V100", "-o", "-name", ".fseventsd", ")", "-prune",
                    "-o", "-type", "f", "(", "-name", "._*", "-o", "-name", ".DS_Store", ")", "-print", "-delete"]
        let data = try await Shell.run("/usr/bin/find", args, mergeErrors: false)
        return String(decoding: data, as: UTF8.self).split(separator: "\n").count
    }
}
