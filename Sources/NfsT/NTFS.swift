import Foundation

enum NTFS {
    static let installCommand = "brew install --cask macfuse && brew install gromgit/fuse/ntfs-3g-mac"

    private static func find(_ name: String) -> String? {
        ["/opt/homebrew/sbin", "/opt/homebrew/bin", "/usr/local/sbin", "/usr/local/bin"]
            .map { "\($0)/\(name)" }
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// Primero el binario incluido en la app. Se ejecuta como administrador: solo rutas conocidas.
    static var mkntfs: String? {
        if let bundled = Bundle.main.path(forResource: "mkntfs", ofType: nil),
           FileManager.default.isExecutableFile(atPath: bundled) { return bundled }
        return find("mkntfs")
    }
    static var ntfs3g: String? { find("ntfs-3g") }
    static var hasFUSE: Bool { FileManager.default.fileExists(atPath: "/Library/Filesystems/macfuse.fs") }
    static var canFormat: Bool { mkntfs != nil }
    static var canWrite: Bool { ntfs3g != nil && hasFUSE }

    private static func freeMountPoint(_ name: String) -> String {
        let base = "/Volumes/" + FileSystemChoice.ntfs.sanitize(name)
        var path = base
        var n = 2
        while FileManager.default.fileExists(atPath: path) { path = "\(base)-\(n)"; n += 1 }
        return path
    }

    private static func mountScript(device: String, point: String, name: String) throws -> String {
        guard let ntfs3g, hasFUSE else { throw ShellError(message: String(localized: "Faltan macFUSE o ntfs-3g")) }
        let volname = FileSystemChoice.ntfs.sanitize(name)
        return "/bin/mkdir -p \(Shell.quote(point)) && \(Shell.quote(ntfs3g)) /dev/\(device) \(Shell.quote(point))"
            + " -o local,allow_other,noappledouble,volname=\(Shell.quote(volname))"
    }

    /// Formatea la partición y, si se pide, la monta con escritura con una sola contraseña.
    /// Devuelve el punto de montaje con escritura (o nil).
    @discardableResult
    static func format(partition: String, temporaryName: String, label: String, mountWritable: Bool,
                       log: @escaping @MainActor (String) -> Void) async throws -> String? {
        guard let mkntfs else { throw ShellError(message: String(localized: "mkntfs no está disponible")) }
        await log(String(localized: "Creando NTFS en \(partition) (se pedirá tu contraseña)…"))
        // El desmontaje puede fallar si ya está desmontado: no debe detener el formato.
        var script = "{ /usr/sbin/diskutil unmount /dev/\(partition) >/dev/null 2>&1 || true; } && "
            + "\(Shell.quote(mkntfs)) -f -L \(Shell.quote(label)) /dev/\(partition)"
        let point = mountWritable ? freeMountPoint(label) : nil
        if let point {
            script += " && { /usr/sbin/diskutil unmount /dev/\(partition) >/dev/null 2>&1 || true; } && "
            script += try mountScript(device: partition, point: point, name: label)
        }
        // Solo si la partición sigue siendo la temporal recién creada.
        let condition = "/usr/sbin/diskutil info /dev/\(partition) | /usr/bin/grep -q \(Shell.quote(temporaryName))"
        try await Privileged.run(script, onlyIf: condition, log: log)
        if point == nil { _ = try? await Shell.run(DiskService.diskutil, ["mount", partition]) }
        return point
    }

    /// Vuelve a montar un volumen NTFS con escritura mediante ntfs-3g.
    @discardableResult
    static func mountWritable(device: String, name: String,
                              log: @escaping @MainActor (String) -> Void) async throws -> String {
        let point = freeMountPoint(name)
        let script = "{ /usr/sbin/diskutil unmount /dev/\(device) >/dev/null 2>&1 || true; } && "
            + (try mountScript(device: device, point: point, name: name))
        let condition = "/usr/sbin/diskutil info /dev/\(device) | /usr/bin/grep -q NTFS"
        try await Privileged.run(script, onlyIf: condition, log: log)
        return point
    }

    /// Abre Terminal e instala macFUSE y ntfs-3g; el usuario escribe su contraseña allí.
    static func writeInstallerScript() throws -> URL {
        let script = """
        #!/bin/zsh
        export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
        if ! command -v brew >/dev/null; then
          echo "\(String(localized: "Primero instala Homebrew desde https://brew.sh y vuelve a intentarlo."))"
          exit 1
        fi
        \(installCommand) && echo "\(String(localized: "Listo. Aprueba macFUSE en Ajustes del Sistema, Privacidad y seguridad, y reinicia el Mac."))"
        """
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("nfst-instalar-ntfs.command")
        try script.write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
        return url
    }
}
