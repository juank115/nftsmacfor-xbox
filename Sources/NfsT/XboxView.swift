import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct XboxView: View {
    @EnvironmentObject var model: AppModel
    @State private var chosen: Set<String> = ["nes", "snes", "gba", "psx"]
    @State private var folder: URL?

    private var root: URL? {
        folder ?? model.selected?.mounted?.mountPoint.map { URL(fileURLWithPath: $0) }
    }

    private var writable: Bool {
        guard let root else { return false }
        return FileManager.default.isWritableFile(atPath: root.path)
    }

    var body: some View {
        Form {
            SwiftUI.Section("1. Destino") {
                LabeledContent("USB", value: root?.path ?? String(localized: "Selecciona un disco montado"))
                HStack {
                    Button("Elegir otra carpeta…") { folder = pick(files: false, multiple: false).first }
                    if folder != nil { Button("Usar el disco seleccionado") { folder = nil } }
                }
                if root != nil && !writable {
                    Label("Solo lectura. Si es NTFS, usa «Montar NTFS con escritura» en la pestaña Formatear.",
                          systemImage: "lock").foregroundStyle(.orange)
                }
                Text("Las guías de Dev Mode suelen recomendar NTFS. Si un emulador no ve tus archivos en exFAT, formatea en NTFS.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            SwiftUI.Section("2. Sistemas") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), alignment: .leading)], alignment: .leading) {
                    ForEach(EmulatorSystem.all) { system in
                        Toggle(system.name, isOn: Binding(
                            get: { chosen.contains(system.id) },
                            set: { if $0 { chosen.insert(system.id) } else { chosen.remove(system.id) } }))
                    }
                }
                Button("Crear carpetas en la USB") { create() }.disabled(!writable || chosen.isEmpty)
            }
            SwiftUI.Section("3. Copiar juegos y BIOS (arrastra o pulsa Añadir)") {
                ForEach(EmulatorSystem.all.filter { chosen.contains($0.id) }) { system in
                    DropRow(title: system.name, detail: system.formats, enabled: writable,
                            add: { copy($0, to: "roms/\(system.id)") },
                            browse: { copy(pick(files: true, multiple: true), to: "roms/\(system.id)") })
                }
                DropRow(title: "BIOS", detail: String(localized: "volcadas de tus consolas"), enabled: writable,
                        add: { copy($0, to: "bios") },
                        browse: { copy(pick(files: true, multiple: true), to: "bios") })
            }
            SwiftUI.Section("4. Terminar") {
                HStack {
                    Button("Limpiar archivos de macOS") { clean(eject: nil) }.disabled(!writable)
                    Button("Limpiar y expulsar") { clean(eject: model.selected) }
                        .disabled(!writable || folder != nil || model.selected == nil)
                }
            }
            SwiftUI.Section("5. En el Xbox") {
                Text("""
                1. Activa Dev Mode: instala «Xbox Dev Mode» desde la Store y registra la consola en Partner Center.
                2. Reinicia en Dev Mode y conecta la USB.
                3. Instala el emulador desde el Device Portal (la dirección aparece en Dev Home).
                4. En Dev Home, cambia el tipo de la app a «Game» para darle más recursos.
                5. En el emulador, apunta la carpeta de contenido a E:\\roms y la de sistema/BIOS a E:\\bios (la letra puede variar).
                """).textSelection(.enabled)
            }
        }
        .formStyle(.grouped)
        .disabled(model.busy)
    }

    private func pick(files: Bool, multiple: Bool) -> [URL] {
        let panel = NSOpenPanel()
        panel.canChooseFiles = files
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = multiple
        return panel.runModal() == .OK ? panel.urls : []
    }

    private func create() {
        guard let root else { return }
        let systems = EmulatorSystem.all.filter { chosen.contains($0.id) }
        model.perform(String(localized: "Creando carpetas")) {
            try XboxPrep.createStructure(root: root, systems: systems)
        }
    }

    private func copy(_ sources: [URL], to sub: String) {
        guard let root, !sources.isEmpty else { return }
        let destination = root.appendingPathComponent(sub)
        model.perform(String(localized: "Copiando a \(sub)")) {
            let count = try await model.track { progress in
                let files = try XboxPrep.plan(sources, into: destination)
                let copied = try await XboxPrep.copy(files, progress: progress)
                try await XboxPrep.verify(copied, progress: progress)
                return copied.count
            }
            model.append(String(localized: "\(count) archivos copiados y verificados."))
        }
    }

    private func clean(eject disk: USBDisk?) {
        guard let root else { return }
        model.perform(disk == nil ? String(localized: "Limpiando") : String(localized: "Limpiando y expulsando")) {
            let count = try await XboxPrep.clean(root: root)
            model.append(String(localized: "Eliminados \(count) archivos de macOS"))
            if let disk { try await DiskService.eject(disk) }
        }
    }
}

struct DropRow: View {
    let title: String
    let detail: String
    let enabled: Bool
    let add: ([URL]) -> Void
    let browse: () -> Void
    @State private var targeted = false

    var body: some View {
        HStack {
            VStack(alignment: .leading) {
                Text(title)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Añadir…", action: browse)
        }
        .padding(4)
        .contentShape(Rectangle())
        .background(targeted ? Color.accentColor.opacity(0.2) : .clear, in: RoundedRectangle(cornerRadius: 6))
        .dropDestination(for: URL.self) { urls, _ in
            guard enabled else { return false }
            add(urls)
            return true
        } isTargeted: { targeted = $0 }
        .disabled(!enabled)
    }
}
