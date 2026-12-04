import Foundation

enum RetroArch {
    static let version = "1.19.1" // última estable con paquete UWP
    static let base = URL(string: "https://buildbot.libretro.com/stable/1.19.1/windows-msvc2019-uwp/x64/")!
    static let files = [
        "RetroArch-msvc2019-UWP_x64.appx",
        "Microsoft.VCLibs.x64.14.00.appx",
        "RetroArch-msvc2019-UWP_x64.cer",
    ]

    static var cache: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("NfsT/RetroArch-\(version)")
    }

    private static func fail(_ name: String) -> ShellError {
        ShellError(message: String(localized: "No se pudo descargar \(name). Revisa tu conexión."))
    }

    /// Descarga a la caché (reutiliza lo ya descargado si el tamaño coincide).
    static func download(progress: @escaping @MainActor (String) -> Void) async throws -> [URL] {
        let fm = FileManager.default
        try fm.createDirectory(at: cache, withIntermediateDirectories: true)
        var result: [URL] = []
        for name in files {
            try Task.checkCancellation()
            let local = cache.appendingPathComponent(name)
            let sizeFile = cache.appendingPathComponent(name + ".size")
            if let expected = (try? String(contentsOf: sizeFile, encoding: .utf8)).flatMap(Int64.init),
               fm.fileExists(atPath: local.path), XboxPrep.size(local) == expected {
                result.append(local)
                continue
            }
            await progress(String(localized: "Descargando \(name)…"))
            let (temp, response) = try await URLSession.shared.download(from: base.appendingPathComponent(name))
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { throw fail(name) }
            try? fm.removeItem(at: local)
            try fm.moveItem(at: temp, to: local)
            let size = XboxPrep.size(local)
            let expected = http.expectedContentLength
            guard size > 0, expected <= 0 || size == expected else { throw fail(name) }
            try String(size).write(to: sizeFile, atomically: true, encoding: .utf8)
            result.append(local)
        }
        return result
    }

    static func copyPlan(_ downloaded: [URL], usb: URL) -> [(URL, URL)] {
        let folder = usb.appendingPathComponent("instaladores/RetroArch")
        return downloaded.map { ($0, folder.appendingPathComponent($0.lastPathComponent)) }
    }

    static func writeInstructions(usb: URL) throws {
        let text = String(localized: """
        Cómo instalar RetroArch en tu Xbox (Dev Mode)

        1. En la consola abre Dev Home y anota la dirección del Device Portal.
        2. Ábrela en el navegador de tu Mac y entra en «Add» (instalar app).
        3. Elige RetroArch-msvc2019-UWP_x64.appx.
        4. Como dependencia, añade Microsoft.VCLibs.x64.14.00.appx.
        5. Instala y, en Dev Home, cambia el tipo de la app a «Game».
        """) + "\n"
        try text.write(to: usb.appendingPathComponent("instaladores/RetroArch/INSTALAR.txt"),
                       atomically: true, encoding: .utf8)
    }
}
