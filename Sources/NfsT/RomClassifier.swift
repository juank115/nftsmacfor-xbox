import Foundation

enum RomClassifier {
    struct Result {
        var files: [(URL, URL)] = []     // (origen, destino)
        var unclassified: [String] = []
        var ignored = 0
        var collisions: [String] = []
        var systems: Set<String> = []
    }

    static let unique: [String: String] = [
        "nes": "nes", "fds": "nes", "sfc": "snes", "smc": "snes", "z64": "n64", "n64": "n64", "v64": "n64",
        "gb": "gb", "gbc": "gbc", "gba": "gba", "nds": "nds", "md": "genesis", "gen": "genesis",
        "smd": "genesis", "sms": "mastersystem", "gdi": "dreamcast", "cdi": "dreamcast",
        "wbfs": "wii", "cso": "psp",
    ]
    /// Extensiones compartidas por varios sistemas: se decide por el nombre de la carpeta.
    static let ambiguous: Set<String> = ["iso", "chd", "cue", "zip", "7z", "bin", "pbp", "rvz", "m3u", "img"]

    private static let aliases: [String: [String]] = [
        "nes": ["nes", "famicom"], "snes": ["snes", "supernintendo", "superfamicom"],
        "n64": ["n64", "nintendo64"], "gb": ["gb", "gameboy"], "gbc": ["gbc", "gameboycolor"],
        "gba": ["gba", "gameboyadvance"], "nds": ["nds", "ds", "nintendods"],
        "genesis": ["genesis", "megadrive"], "mastersystem": ["mastersystem", "sms"],
        "saturn": ["saturn", "segasaturn"], "dreamcast": ["dreamcast", "dc"],
        "psx": ["psx", "ps1", "playstation", "playstation1"], "ps2": ["ps2", "playstation2"],
        "psp": ["psp"], "gc": ["gc", "gamecube", "ngc"], "wii": ["wii"],
        "arcade": ["arcade", "mame", "fbneo"],
    ]

    static func system(forFolder name: String) -> String? {
        let key = name.lowercased().filter { $0.isLetter || $0.isNumber }
        return aliases.first { $0.value.contains(key) }?.key
    }

    /// Archivos de pista citados por un .cue o .gdi.
    static func tracks(of sheet: URL) -> [URL] {
        guard let text = (try? String(contentsOf: sheet, encoding: .utf8))
                ?? (try? String(contentsOf: sheet, encoding: .isoLatin1)) else { return [] }
        let pattern = sheet.pathExtension.lowercased() == "cue"
            ? #"(?im)^\s*FILE\s+(?:"([^"]+)"|(\S+))"#
            : #"(?m)^[ \t]*\d+[ \t]+\d+[ \t]+\d+[ \t]+\d+[ \t]+(?:"([^"]+)"|(\S+))"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let folder = sheet.deletingLastPathComponent()
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
            let range = Range(match.range(at: 1), in: text) ?? Range(match.range(at: 2), in: text)
            guard let range else { return nil }
            let name = String(text[range])
            // Solo nombres dentro de la misma carpeta.
            guard !name.contains("/"), !name.contains("\\"), name != ".." else { return nil }
            let url = folder.appendingPathComponent(name)
            return FileManager.default.fileExists(atPath: url.path) ? url : nil
        }
    }

    static func classify(source: URL, usb: URL) throws -> Result {
        var result = Result()
        let all = try XboxPrep.plan([source], into: URL(fileURLWithPath: "/_")).map(\.0)
            .filter { !$0.lastPathComponent.hasPrefix(".") }
            .sorted { $0.path < $1.path }
        let roms = usb.appendingPathComponent("roms")
        let rootDepth = source.standardizedFileURL.pathComponents.count - 1
        var handled: Set<String> = []
        var targets: Set<String> = []

        func folderSystem(_ file: URL) -> String? {
            let parts = file.standardizedFileURL.pathComponents.dropLast().dropFirst(max(rootDepth, 0))
            return parts.reversed().lazy.compactMap { system(forFolder: $0) }.first
        }
        func add(_ file: URL, _ subpath: String) {
            handled.insert(file.standardizedFileURL.path)
            let target = roms.appendingPathComponent(subpath)
            // La USB no distingue mayúsculas.
            if targets.insert(target.path.lowercased()).inserted {
                result.files.append((file, target))
            } else {
                result.collisions.append(file.lastPathComponent)
            }
        }
        func place(_ file: URL) {
            let ext = file.pathExtension.lowercased()
            guard unique[ext] != nil || ambiguous.contains(ext) else { result.ignored += 1; return }
            let found = folderSystem(file) ?? unique[ext]
            let system = found ?? "_sin_clasificar"
            if found == nil { result.unclassified.append(file.lastPathComponent) } else { result.systems.insert(system) }
            var prefix = system
            // Los .gdi usan nombres de pista repetidos (track01…): cada juego en su carpeta.
            if ext == "gdi" { prefix += "/" + file.deletingPathExtension().lastPathComponent }
            add(file, "\(prefix)/\(file.lastPathComponent)")
            if ext == "cue" || ext == "gdi" {
                for track in tracks(of: file) where !handled.contains(track.standardizedFileURL.path) {
                    add(track, "\(prefix)/\(track.lastPathComponent)")
                }
            }
        }
        // Primero las hojas .cue/.gdi para que arrastren sus pistas.
        for file in all where ["cue", "gdi"].contains(file.pathExtension.lowercased()) { place(file) }
        for file in all where !handled.contains(file.standardizedFileURL.path) { place(file) }
        return result
    }
}
