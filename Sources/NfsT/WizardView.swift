import AppKit
import SwiftUI

struct WizardView: View {
    @EnvironmentObject var model: AppModel
    @State private var useNTFS = NTFS.canWrite
    @State private var roms: URL?
    @State private var bios: URL?
    @State private var retroArch = true
    @State private var eject = true
    @State private var confirmation: USBDisk?

    private var options: PrepareOptions {
        PrepareOptions(fileSystem: useNTFS ? .ntfs : .exfat, label: "XBOXUSB",
                       romsFolder: roms, biosFolder: bios, retroArch: retroArch, eject: eject)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                header
                if model.stage != nil && (model.busy || model.summary != nil) {
                    progressCard
                } else if let disk = model.selected {
                    optionsCard
                    Button {
                        confirmation = disk
                    } label: {
                        Label("Preparar USB para Xbox", systemImage: "wand.and.stars")
                            .font(.title3.bold()).padding(.horizontal, 20).padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent).tint(.green).controlSize(.large)
                    .disabled(model.busy)
                } else {
                    card {
                        VStack(spacing: 8) {
                            Image(systemName: "cable.connector").font(.largeTitle).symbolEffect(.pulse)
                            Text(model.disks.isEmpty ? "Conecta una USB para empezar" : "Elige una USB en la barra lateral")
                                .font(.headline)
                        }
                        .frame(maxWidth: .infinity).padding()
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity)
            .animation(.snappy, value: model.busy)
            .animation(.snappy, value: model.selectedID)
        }
        .confirmationDialog("¿Borrar la USB y prepararla?", isPresented: Binding(
            get: { confirmation != nil }, set: { if !$0 { confirmation = nil } }), presenting: confirmation) { disk in
            Button("Borrar \(disk.title) (\(disk.sizeText))", role: .destructive) {
                model.prepare(disk, options: options)
            }
            Button("Cancelar", role: .cancel) {}
        } message: { disk in
            Text("Se borrará TODO el contenido de \(disk.title) · \(disk.mediaName) · \(disk.sizeText) · \(disk.id). No se puede deshacer.")
        }
    }

    private var header: some View {
        VStack(spacing: 6) {
            Image(systemName: "gamecontroller.fill")
                .font(.system(size: 44))
                .foregroundStyle(.linearGradient(colors: [.green, .teal], startPoint: .top, endPoint: .bottom))
            Text("Tu USB lista para Xbox Dev Mode").font(.title.bold())
            Text("Formatea, organiza, copia, verifica y expulsa en un solo paso.").foregroundStyle(.secondary)
        }
    }

    private var optionsCard: some View {
        card {
            VStack(alignment: .leading, spacing: 12) {
                Picker("Formato", selection: $useNTFS) {
                    Text("NTFS").tag(true)
                    Text("exFAT").tag(false)
                }
                .pickerStyle(.segmented)
                if useNTFS && !NTFS.canWrite {
                    Label("Sin macFUSE y ntfs-3g solo se formatea; no se copian archivos.", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                    Button("Instalar componentes…") { installComponents(model) }
                }
                Divider()
                folderRow("Carpeta de juegos", $roms)
                folderRow("Carpeta de BIOS", $bios)
                Toggle("Incluir RetroArch \(RetroArch.version) para Xbox", isOn: $retroArch)
                Toggle("Expulsar al terminar", isOn: $eject)
                Text("Los juegos se ordenan por extensión y por el nombre de su carpeta (por ejemplo, «psx»).")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func folderRow(_ title: LocalizedStringKey, _ url: Binding<URL?>) -> some View {
        HStack {
            VStack(alignment: .leading) {
                Text(title)
                Group {
                    if let path = url.wrappedValue?.path { Text(verbatim: path) } else { Text("Opcional") }
                }
                .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            if url.wrappedValue != nil {
                Button { url.wrappedValue = nil } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.borderless)
            }
            Button("Elegir…") {
                let panel = NSOpenPanel()
                panel.canChooseFiles = false
                panel.canChooseDirectories = true
                if panel.runModal() == .OK { url.wrappedValue = panel.url }
            }
        }
    }

    private var progressCard: some View {
        card {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(PrepareStage.allCases) { stage in
                    HStack {
                        icon(for: stage)
                        Text(stage.title).fontWeight(stage == model.stage && model.busy ? .semibold : .regular)
                    }
                }
                if let summary = model.summary, !model.busy {
                    Divider()
                    Label("¡Listo!", systemImage: "party.popper.fill").font(.headline).foregroundStyle(.green)
                    ForEach(summary, id: \.self) { Text($0) }
                    Button("Preparar otra USB") { model.summary = nil; model.stage = nil }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private func icon(for stage: PrepareStage) -> some View {
        let current = model.stage?.rawValue ?? 0
        if model.summary != nil || stage.rawValue < current {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        } else if stage.rawValue == current {
            ProgressView().controlSize(.small).frame(width: 16)
        } else {
            Image(systemName: "circle").foregroundStyle(.secondary)
        }
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .padding(18)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.quaternary))
    }
}

@MainActor
func installComponents(_ model: AppModel) {
    do {
        NSWorkspace.shared.open(try NTFS.writeInstallerScript())
    } catch {
        model.errorMessage = error.localizedDescription
    }
}

struct HistoryView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        if model.history.isEmpty {
            ContentUnavailableView("Sin operaciones todavía", systemImage: "clock")
        } else {
            List {
                ForEach(model.history) { entry in
                    DisclosureGroup {
                        Text(entry.details).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                    } label: {
                        Image(systemName: entry.success ? "checkmark.circle.fill" : "xmark.octagon.fill")
                            .foregroundStyle(entry.success ? .green : .red)
                        Text(entry.title)
                        Spacer()
                        Text(entry.date, format: .dateTime).foregroundStyle(.secondary)
                    }
                }
            }
            .toolbar {
                Button("Exportar…") { export() }
                Button("Borrar historial") { model.clearHistory() }
            }
        }
    }

    private func export() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "NfsT-historial.txt"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try History.export(model.history).write(to: url, atomically: true, encoding: .utf8)
        } catch {
            model.errorMessage = error.localizedDescription
        }
    }
}
