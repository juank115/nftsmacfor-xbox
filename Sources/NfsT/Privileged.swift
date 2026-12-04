import Foundation

/// Ejecuta como administrador. Si la privacidad de macOS bloquea el acceso directo al disco,
/// repite el paso en Terminal (donde sudo sí puede) y espera el resultado.
enum Privileged {
    /// `condition` se comprueba justo antes de ejecutar, para no tocar un disco que ya cambió.
    static func run(_ script: String, onlyIf condition: String,
                    log: @escaping @MainActor (String) -> Void) async throws {
        do {
            await log(try await Shell.admin("\(condition) && { \(script) ; }"))
        } catch let error as ShellError where error.message.contains("Operation not permitted") {
            await log(String(localized: "macOS bloqueó el acceso al disco. Continúa en la ventana de Terminal: escribe allí tu contraseña."))
            try await runInTerminal(script, onlyIf: condition)
        }
    }

    static func terminalScript(_ script: String, onlyIf condition: String, status: URL) -> String {
        let intro = String(localized: "NfsT necesita terminar este paso aquí. Escribe tu contraseña (no se ve al teclear) y pulsa Intro.")
        let denied = String(localized: "Si aparece «Operation not permitted», activa Terminal en Ajustes del Sistema, Privacidad y seguridad, Acceso total al disco.")
        let done = String(localized: "Terminado. Puedes cerrar esta ventana y volver a NfsT.")
        return """
        #!/bin/zsh
        echo \(Shell.quote(intro))
        code=1
        trap 'echo $code > \(status.path.replacingOccurrences(of: "'", with: ""))' EXIT
        if \(condition); then
          sudo /bin/sh -c \(Shell.quote(script))
          code=$?
        fi
        if [ $code -eq 0 ]; then echo \(Shell.quote(done)); else echo \(Shell.quote(denied)); fi

        """
    }

    private static func runInTerminal(_ script: String, onlyIf condition: String) async throws {
        let fm = FileManager.default
        // Carpeta temporal privada del usuario.
        let dir = fm.temporaryDirectory.appendingPathComponent("nfst-\(UUID().uuidString)")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        // Al borrar el script, una ventana abandonada ya no puede repetirlo.
        defer { try? fm.removeItem(at: dir) }
        let command = dir.appendingPathComponent("nfst-formato.command")
        let status = dir.appendingPathComponent("estado")
        try terminalScript(script, onlyIf: condition, status: status)
            .write(to: command, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: command.path)
        _ = try await Shell.run("/usr/bin/open", ["-a", "Terminal", command.path])

        for _ in 0..<600 {
            try await Task.sleep(for: .seconds(1))
            guard let text = try? String(contentsOf: status, encoding: .utf8), text.hasSuffix("\n") else { continue }
            if text.trimmingCharacters(in: .whitespacesAndNewlines) == "0" { return }
            throw ShellError(message: String(localized: "El paso en Terminal no se completó. Revisa esa ventana."))
        }
        throw ShellError(message: String(localized: "Se agotó el tiempo esperando a Terminal."))
    }
}
