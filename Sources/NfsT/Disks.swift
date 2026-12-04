import Foundation

struct USBDisk: Identifiable, Hashable {
    struct Volume: Hashable {
        let device: String
        let name: String
        let mountPoint: String?
        let fileSystem: String
    }
    let id: String          // p. ej. "disk4"
    let mediaName: String
    let size: Int64
    let volumes: [Volume]

    var sizeText: String { ByteCountFormatter.string(fromByteCount: size, countStyle: .file) }
    var title: String {
        let names = volumes.map(\.name).filter { !$0.isEmpty && $0 != "EFI" }
        return names.isEmpty ? mediaName : names.joined(separator: ", ")
    }
    var mounted: Volume? { volumes.first { $0.mountPoint != nil && $0.name != "EFI" } }
}

enum FileSystemChoice: String, CaseIterable, Identifiable {
    case exfat = "exFAT"
    case ntfs = "NTFS"
    case fat32 = "FAT32"
    var id: String { rawValue }

    var help: String {
        switch self {
        case .exfat: return String(localized: "Nativo en macOS, Windows y Xbox. Sin límite práctico de tamaño. No requiere nada extra.")
        case .ntfs: return String(localized: "El formato habitual en guías de Xbox Dev Mode. Pide contraseña de administrador.")
        case .fat32: return String(localized: "Máxima compatibilidad con equipos antiguos. Archivos de máximo 4 GB.")
        }
    }

    var maxLabel: Int { self == .ntfs ? 32 : 11 }

    func sanitize(_ label: String) -> String {
        let allowed = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_- ")
        var s = String(label.filter { allowed.contains($0) }.prefix(maxLabel))
            .trimmingCharacters(in: .whitespaces)
        if self == .fat32 { s = s.uppercased() }
        return s.isEmpty || s.hasPrefix("-") ? "USB" : s
    }
}

enum DiskService {
    static let diskutil = "/usr/sbin/diskutil"

    static func plist(_ args: [String]) async throws -> [String: Any] {
        let data = try await Shell.run(diskutil, args, mergeErrors: false)
        guard let dict = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            throw ShellError(message: String(localized: "Respuesta inesperada de diskutil"))
        }
        return dict
    }

    static func wholeDisk(of device: String) -> String {
        guard let r = device.range(of: "^disk[0-9]+", options: .regularExpression) else { return device }
        return String(device[r])
    }

    /// Discos que contienen el sistema en uso; nunca se ofrecen para borrar.
    static func systemDisks() async throws -> Set<String> {
        let root = try await plist(["info", "-plist", "/"])
        var result: Set<String> = ["disk0"]
        if let parent = root["ParentWholeDisk"] as? String { result.insert(parent) }
        for store in root["APFSPhysicalStores"] as? [[String: Any]] ?? [] {
            if let dev = store["APFSPhysicalStore"] as? String { result.insert(wholeDisk(of: dev)) }
        }
        return result
    }

    static func externalDisks() async throws -> [USBDisk] {
        let list = try await plist(["list", "-plist", "external", "physical"])
        let excluded = try await systemDisks()
        var disks: [USBDisk] = []
        for entry in list["AllDisksAndPartitions"] as? [[String: Any]] ?? [] {
            guard let id = entry["DeviceIdentifier"] as? String, !excluded.contains(id),
                  entry["OSInternal"] as? Bool != true,
                  let info = try? await plist(["info", "-plist", id]),
                  info["Internal"] as? Bool != true else { continue }
            var parts = entry["Partitions"] as? [[String: Any]] ?? []
            if parts.isEmpty { parts = [entry] }
            var volumes: [USBDisk.Volume] = []
            for part in parts {
                guard let dev = part["DeviceIdentifier"] as? String else { continue }
                let pinfo = (try? await plist(["info", "-plist", dev])) ?? [:]
                let mount = pinfo["MountPoint"] as? String
                volumes.append(.init(
                    device: dev,
                    name: pinfo["VolumeName"] as? String ?? "",
                    mountPoint: (mount?.isEmpty ?? true) ? nil : mount,
                    fileSystem: pinfo["FilesystemName"] as? String ?? part["Content"] as? String ?? ""))
            }
            disks.append(USBDisk(
                id: id,
                mediaName: info["MediaName"] as? String ?? id,
                size: (info["TotalSize"] as? NSNumber)?.int64Value ?? 0,
                volumes: volumes))
        }
        return disks
    }

    /// Los números de disco se reasignan al reconectar: confirmar que sigue siendo el mismo.
    static func verify(_ disk: USBDisk) async throws {
        let current = try await externalDisks()
        guard current.contains(where: { $0.id == disk.id && $0.size == disk.size && $0.mediaName == disk.mediaName }) else {
            throw ShellError(message: String(localized: "El disco cambió o se desconectó. Actualiza la lista y vuelve a seleccionarlo."))
        }
    }

    /// Partición de datos recién creada (no se asume que sea s1).
    static func dataPartition(of disk: String) async throws -> String {
        let list = try await plist(["list", "-plist", disk])
        let parts = (list["AllDisksAndPartitions"] as? [[String: Any]])?.first?["Partitions"] as? [[String: Any]] ?? []
        guard let dev = parts.last(where: { $0["Content"] as? String != "EFI" })?["DeviceIdentifier"] as? String else {
            throw ShellError(message: String(localized: "No se encontró la partición nueva"))
        }
        return dev
    }

    static func mountPoint(of device: String) async throws -> String {
        for _ in 0..<20 {
            if let mount = try await plist(["info", "-plist", device])["MountPoint"] as? String, !mount.isEmpty {
                return mount
            }
            _ = try? await Shell.run(diskutil, ["mount", device])
            try await Task.sleep(for: .milliseconds(500))
        }
        throw ShellError(message: String(localized: "El volumen no se montó"))
    }

    /// Devuelve el punto de montaje con escritura, o nil si el resultado es NTFS sin escritura.
    @discardableResult
    static func format(_ disk: USBDisk, as fs: FileSystemChoice, label: String, mountNTFS: Bool = false,
                       log: @escaping @MainActor (String) -> Void) async throws -> String? {
        try await verify(disk)
        if fs == .ntfs && !NTFS.canFormat { throw ShellError(message: String(localized: "mkntfs no está disponible")) }
        let name = fs.sanitize(label)
        let dev = "/dev/\(disk.id)"
        // NTFS parte de exFAT: ambos usan el tipo de partición MBR 0x07.
        let personality = fs == .fat32 ? "FAT32" : "ExFAT"
        let initial = fs == .ntfs ? "NT\(Int.random(in: 100000...999999))" : name
        await log(String(localized: "Borrando \(dev) (\(personality), MBR)…"))
        let out = try await Shell.run(diskutil, ["eraseDisk", personality, initial, "MBR", dev])
        await log(String(decoding: out, as: UTF8.self))
        let partition = try await dataPartition(of: disk.id)
        var mount: String?
        if fs == .ntfs {
            do {
                try await verify(disk)
                mount = try await NTFS.format(partition: partition, temporaryName: initial, label: name,
                                              mountWritable: mountNTFS, log: log)
            } catch {
                await restoreName(partition: partition, temporary: initial, label: name, log: log)
                throw error
            }
        } else {
            mount = try await mountPoint(of: partition)
        }
        await log(String(localized: "✅ Formato \(fs.rawValue) terminado."))
        return mount
    }

    /// Si NTFS no se completó, la USB queda en exFAT: quitarle el nombre temporal.
    private static func restoreName(partition: String, temporary: String, label: String,
                                    log: @escaping @MainActor (String) -> Void) async {
        _ = try? await Shell.run(diskutil, ["mount", partition])
        guard (try? await plist(["info", "-plist", partition])["VolumeName"] as? String) == temporary else { return }
        let name = FileSystemChoice.exfat.sanitize(label)
        if (try? await Shell.run(diskutil, ["rename", partition, name])) != nil {
            await log(String(localized: "No se creó NTFS. La USB quedó en exFAT con el nombre \(name)."))
        }
    }

    static func eject(_ disk: USBDisk) async throws {
        do {
            _ = try await Shell.run(diskutil, ["eject", "/dev/\(disk.id)"])
        } catch {
            // Un volumen montado por ntfs-3g (como root) puede requerir administrador.
            _ = try await Shell.admin("/usr/sbin/diskutil eject /dev/\(disk.id)")
        }
    }
}
