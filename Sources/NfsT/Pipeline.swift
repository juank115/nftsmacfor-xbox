import Foundation

struct PrepareOptions: Sendable {
    var fileSystem: FileSystemChoice
    var label: String
    var romsFolder: URL?
    var biosFolder: URL?
    var retroArch: Bool
    var eject: Bool
    /// NTFS sin macFUSE/ntfs-3g: solo se puede formatear.
    var formatOnly: Bool { fileSystem == .ntfs && !NTFS.canWrite }
}

enum PrepareStage: Int, CaseIterable, Identifiable {
    case check, download, format, folders, copy, verify, finish
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .check: return String(localized: "Comprobar archivos y espacio")
        case .download: return String(localized: "Descargar RetroArch")
        case .format: return String(localized: "Formatear la USB")
        case .folders: return String(localized: "Crear carpetas")
        case .copy: return String(localized: "Copiar juegos y archivos")
        case .verify: return String(localized: "Verificar la copia")
        case .finish: return String(localized: "Limpiar y expulsar")
        }
    }
}

/// Flujo completo. Todo lo que puede fallar sin riesgo ocurre antes de borrar.
enum Pipeline {
    @MainActor
    static func run(disk: USBDisk, options: PrepareOptions, model: AppModel) async throws -> [String] {
        var notes: [String] = []
        func enter(_ stage: PrepareStage) throws {
            try Task.checkCancellation()
            model.stage = stage
            model.status = stage.title
            model.progress = nil
            model.append("• \(stage.title)")
        }

        try enter(.check)
        let sources = [options.romsFolder, options.biosFolder].compactMap { $0 }
        let mounts = disk.volumes.compactMap(\.mountPoint)
        for source in sources where !options.formatOnly {
            let path = source.resolvingSymlinksInPath().path
            if mounts.contains(where: { path == $0 || path.hasPrefix($0 + "/") }) {
                throw ShellError(message: String(localized: "La carpeta de origen está en la USB que se va a borrar."))
            }
            guard FileManager.default.isReadableFile(atPath: path) else {
                throw ShellError(message: String(localized: "No se puede leer \(path)"))
            }
        }
        // Planificar con una raíz ficticia para medir antes de borrar.
        let placeholder = URL(fileURLWithPath: "/_usb")
        let preview = try await plan(options, usb: placeholder)

        try enter(.download)
        var downloaded: [URL] = []
        if options.retroArch && !options.formatOnly {
            downloaded = try await RetroArch.download { model.status = $0 }
        }

        let needed = (preview.files.map(\.0) + downloaded).reduce(Int64(0)) { $0 + XboxPrep.size($1) }
        if needed > disk.size / 100 * 95 {
            let text = ByteCountFormatter.string(fromByteCount: needed, countStyle: .file)
            throw ShellError(message: String(localized: "No cabe: se necesitan \(text) y la USB tiene \(disk.sizeText). No se borró nada."))
        }

        try enter(.format)
        let mount = try await DiskService.format(disk, as: options.fileSystem, label: options.label,
                                                 mountNTFS: !options.formatOnly) { model.append($0) }
        if options.formatOnly {
            notes.append(String(localized: "Formateada en NTFS. Para copiar archivos instala macFUSE y ntfs-3g."))
            if options.eject {
                try enter(.finish)
                try await DiskService.eject(disk)
            }
            return notes
        }
        guard let mount else { throw ShellError(message: String(localized: "El volumen no se montó")) }
        let usb = URL(fileURLWithPath: mount)

        try enter(.folders)
        try XboxPrep.createStructure(root: usb, systems: EmulatorSystem.all)

        try enter(.copy)
        let work = try await plan(options, usb: usb)
        let files = work.files + RetroArch.copyPlan(downloaded, usb: usb)
        let copied = try await model.track { progress in try await XboxPrep.copy(files, progress: progress) }
        if !downloaded.isEmpty { try RetroArch.writeInstructions(usb: usb) }

        try enter(.verify)
        try await model.track { progress in try await XboxPrep.verify(copied, progress: progress) }
        notes.append(String(localized: "\(copied.count) archivos copiados y verificados."))
        if !work.unclassified.isEmpty {
            notes.append(String(localized: "\(work.unclassified.count) sin clasificar en roms/_sin_clasificar: muévelos a su sistema."))
            model.append(work.unclassified.joined(separator: "\n"))
        }
        if !work.collisions.isEmpty {
            notes.append(String(localized: "\(work.collisions.count) con nombre repetido no se copiaron (ver registro)."))
            model.append(work.collisions.joined(separator: "\n"))
        }
        if work.ignored > 0 { notes.append(String(localized: "\(work.ignored) archivos que no son juegos se omitieron.")) }

        try enter(.finish)
        let removed = try await XboxPrep.clean(root: usb)
        model.append(String(localized: "Eliminados \(removed) archivos de macOS"))
        if options.eject {
            try await DiskService.eject(disk)
            notes.append(String(localized: "USB expulsada: ya puedes desconectarla."))
        }
        return notes
    }

    static func plan(_ options: PrepareOptions, usb: URL) async throws -> RomClassifier.Result {
        if options.formatOnly { return RomClassifier.Result() }
        return try await Task.detached {
            var result = RomClassifier.Result()
            if let roms = options.romsFolder { result = try RomClassifier.classify(source: roms, usb: usb) }
            if let bios = options.biosFolder {
                let children = try FileManager.default.contentsOfDirectory(at: bios, includingPropertiesForKeys: nil)
                    .filter { !$0.lastPathComponent.hasPrefix(".") }
                result.files += try XboxPrep.plan(children, into: usb.appendingPathComponent("bios"))
            }
            return result
        }.value
    }
}
