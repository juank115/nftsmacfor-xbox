import XCTest
@testable import NfsT

/// Ninguna prueba toca discos reales: todo ocurre en carpetas temporales.
final class NfsTTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("nfst-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    @discardableResult
    private func write(_ path: String, _ text: String = "x") throws -> URL {
        let url = dir.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: false, encoding: .utf8)
        return url
    }

    private func classify() throws -> (RomClassifier.Result, [String]) {
        let usb = dir.appendingPathComponent("usb")
        let result = try RomClassifier.classify(source: dir.appendingPathComponent("src"), usb: usb)
        let paths = result.files.map { String($0.1.path.dropFirst(usb.path.count + 1)) }.sorted()
        return (result, paths)
    }

    func testLabelsAreSanitized() {
        XCTAssertEqual(FileSystemChoice.fat32.sanitize("mi usb; rm -rf /"), "MI USB RM -")
        XCTAssertEqual(FileSystemChoice.ntfs.sanitize("-x"), "USB")
        XCTAssertEqual(FileSystemChoice.ntfs.sanitize("$(reboot)`'\""), "reboot")
        XCTAssertEqual(FileSystemChoice.exfat.sanitize("   "), "USB")
        XCTAssertEqual(FileSystemChoice.exfat.sanitize("ABCDEFGHIJKLMNOP").count, 11)
    }

    func testWholeDisk() {
        XCTAssertEqual(DiskService.wholeDisk(of: "disk6s1"), "disk6")
        XCTAssertEqual(DiskService.wholeDisk(of: "disk12"), "disk12")
    }

    func testShellQuoteSurvivesTheShell() async throws {
        let nasty = "a b'c\"$(echo no)\\d;`id`"
        let out = try await Shell.run("/bin/sh", ["-c", "printf %s \(Shell.quote(nasty))"])
        XCTAssertEqual(String(decoding: out, as: UTF8.self), nasty)
    }

    func testShellReportsFailures() async {
        do {
            _ = try await Shell.run("/bin/sh", ["-c", "echo roto; exit 3"])
            XCTFail("debía fallar")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("roto"))
        }
    }

    func testClassifiesByExtensionAndFolder() throws {
        try write("src/mario.NES")
        try write("src/psx/juego.iso")
        try write("src/PlayStation 2/otro.iso")
        try write("src/suelto.iso")
        try write("src/nota.txt")
        try write("src/.DS_Store")
        let (result, paths) = try classify()
        XCTAssertEqual(paths, ["roms/_sin_clasificar/suelto.iso", "roms/nes/mario.NES",
                               "roms/ps2/otro.iso", "roms/psx/juego.iso"])
        XCTAssertEqual(result.unclassified, ["suelto.iso"])
        XCTAssertEqual(result.ignored, 1)
    }

    func testCueAndGdiKeepTheirTracks() throws {
        try write("src/psx/crash.cue", "FILE \"crash.bin\" BINARY\n  TRACK 01 MODE2/2352\n")
        try write("src/psx/crash.bin")
        try write("src/dreamcast/Juego/a.gdi", "1\n1 0 4 2352 track01.bin 0\n")
        try write("src/dreamcast/Juego/track01.bin")
        let (_, paths) = try classify()
        XCTAssertEqual(paths, ["roms/dreamcast/a/a.gdi", "roms/dreamcast/a/track01.bin",
                               "roms/psx/crash.bin", "roms/psx/crash.cue"])
    }

    func testTracksCannotEscapeTheirFolder() throws {
        try write("secreto.bin")
        let cue = try write("src/mal.cue", "FILE \"../secreto.bin\" BINARY\n")
        XCTAssertTrue(RomClassifier.tracks(of: cue).isEmpty)
    }

    func testDuplicateNamesAreReportedNotOverwritten() throws {
        try write("src/a/juego.nes")
        try write("src/b/JUEGO.nes")
        let (result, paths) = try classify()
        XCTAssertEqual(paths.count, 1)
        XCTAssertEqual(result.collisions.count, 1)
    }

    func testStructure() throws {
        try XboxPrep.createStructure(root: dir, systems: EmulatorSystem.all)
        for path in ["roms/nes", "roms/wii", "bios", "saves", "states", "LEEME-XBOX.txt"] {
            XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent(path).path), path)
        }
    }

    func testCopyVerifiesAndDetectsCorruption() async throws {
        try write("src/sub/juego.gba", String(repeating: "abc", count: 3_000_000))
        try write("src/._basura")
        let files = try XboxPrep.plan([dir.appendingPathComponent("src")], into: dir.appendingPathComponent("usb"))
        XCTAssertEqual(files.count, 1)
        let copied = try await XboxPrep.copy(files) { _, _ in }
        try await XboxPrep.verify(copied) { _, _ in }
        XCTAssertTrue(FileManager.default.contentsEqual(atPath: files[0].0.path, andPath: files[0].1.path))

        try write("usb/src/sub/juego.gba", "dañado")
        do {
            try await XboxPrep.verify(copied) { _, _ in }
            XCTFail("no detectó el cambio")
        } catch {}

        // Volver a copiar repara el archivo.
        let again = try await XboxPrep.copy(files) { _, _ in }
        try await XboxPrep.verify(again) { _, _ in }
    }

    func testCleanRemovesOnlyMacJunk() async throws {
        try write("usb/roms/._juego")
        try write("usb/.DS_Store")
        let keep = try write("usb/roms/juego.nes")
        let removed = try await XboxPrep.clean(root: dir.appendingPathComponent("usb"))
        XCTAssertEqual(removed, 2)
        XCTAssertTrue(FileManager.default.fileExists(atPath: keep.path))
    }

    /// El script de Terminal no debe ejecutar nada si la comprobación del disco falla.
    func testTerminalScriptRespectsCondition() async throws {
        let status = dir.appendingPathComponent("estado")
        let marker = dir.appendingPathComponent("ejecutado")
        let script = Privileged.terminalScript("touch \(Shell.quote(marker.path))", onlyIf: "false", status: status)
        let file = try write("t.command", script)
        _ = try await Shell.run("/bin/zsh", [file.path])
        XCTAssertEqual(try String(contentsOf: status, encoding: .utf8), "1\n")
        XCTAssertFalse(FileManager.default.fileExists(atPath: marker.path))
    }

    func testHistoryExport() {
        let text = History.export([HistoryEntry(date: .now, title: "Prueba", success: false, details: "detalle")])
        XCTAssertTrue(text.contains("ERROR Prueba\ndetalle"))
    }

    func testTranslationsKeepPlaceholders() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let out = dir.appendingPathComponent("l10n")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["python3", "-I", root.appendingPathComponent("scripts/localize.py").path, out.path]
        try process.run()
        process.waitUntilExit()
        let table = try XCTUnwrap(NSDictionary(contentsOf: out.appendingPathComponent("en.lproj/Localizable.strings")) as? [String: String])
        func marks(_ s: String) -> [String] {
            s.matches(of: #/%(@|lld)/#).map { String($0.0) }.sorted()
        }
        for (key, value) in table { XCTAssertEqual(marks(key), marks(value), key) }
    }
}
