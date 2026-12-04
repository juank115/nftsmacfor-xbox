import Foundation

struct ShellError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

enum Shell {
    /// Ejecuta un binario sin pasar por shell y devuelve stdout+stderr (o solo stdout).
    static func run(_ path: String, _ args: [String], mergeErrors: Bool = true) async throws -> Data {
        try await Task.detached {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: path)
            p.arguments = args
            let out = Pipe()
            p.standardOutput = out
            p.standardError = mergeErrors ? out : FileHandle.nullDevice
            p.standardInput = FileHandle.nullDevice
            try p.run()
            let data = out.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            guard p.terminationStatus == 0 else {
                let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                throw ShellError(message: "\((path as NSString).lastPathComponent) falló (\(p.terminationStatus)): \(text)")
            }
            return data
        }.value
    }

    static func quote(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    /// Ejecuta un script como administrador; macOS pide la contraseña.
    static func admin(_ script: String) async throws -> String {
        let escaped = script
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let data = try await run("/usr/bin/osascript",
                                 ["-e", "do shell script \"\(escaped)\" with administrator privileges"])
        return String(decoding: data, as: UTF8.self)
    }
}
