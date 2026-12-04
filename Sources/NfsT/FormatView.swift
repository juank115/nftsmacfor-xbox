import AppKit
import SwiftUI

struct FormatView: View {
    @EnvironmentObject var model: AppModel
    @State private var fs = FileSystemChoice.exfat
    @State private var label = "XBOXUSB"
    @State private var confirming = false
    @State private var typed = ""
    @State private var target: USBDisk?
    @State private var depsTick = 0

    var body: some View {
        if let disk = model.selected {
            Form {
                SwiftUI.Section("Disco") {
                    LabeledContent("Dispositivo", value: "\(disk.mediaName) (\(disk.id))")
                    LabeledContent("Capacidad", value: disk.sizeText)
                    ForEach(disk.volumes, id: \.device) { v in
                        LabeledContent(v.name.isEmpty ? v.device : v.name, value: v.fileSystem)
                    }
                }
                SwiftUI.Section("Nuevo formato") {
                    Picker("Sistema de archivos", selection: $fs) {
                        ForEach(FileSystemChoice.allCases) { Text($0.rawValue).tag($0) }
                    }
                    Text(fs.help).font(.caption).foregroundStyle(.secondary)
                    TextField("Nombre", text: $label)
                    LabeledContent("Se guardará como", value: fs.sanitize(label))
                }
                if fs == .ntfs { NTFSDependencies(tick: $depsTick) }
                SwiftUI.Section {
                    HStack {
                        Button("Expulsar") {
                            model.perform(String(localized: "Expulsando \(disk.title)")) { try await DiskService.eject(disk) }
                        }
                        if fs == .ntfs || disk.volumes.contains(where: { $0.fileSystem.contains("NTFS") }) {
                            Button("Montar NTFS con escritura") { mount(disk) }
                                .disabled(!NTFS.canWrite)
                        }
                        Spacer()
                        Button("Formatear…", role: .destructive) {
                            target = disk
                            typed = ""
                            confirming = true
                        }
                        .disabled(fs == .ntfs && !NTFS.canFormat)
                    }
                }
            }
            .formStyle(.grouped)
            .disabled(model.busy)
            .alert("Se borrará TODO el disco", isPresented: $confirming, presenting: target) { disk in
                TextField("Escribe \(disk.id)", text: $typed)
                Button("Borrar y formatear", role: .destructive) { format(disk) }
                Button("Cancelar", role: .cancel) {}
            } message: { disk in
                Text("\(disk.title) · \(disk.mediaName) · \(disk.sizeText)\nTodas sus particiones se perderán. Escribe \(disk.id) para confirmar.")
            }
        } else {
            ContentUnavailableView("Selecciona un disco", systemImage: "externaldrive",
                                   description: Text("Conecta una USB y elígela en la barra lateral."))
        }
    }

    private func format(_ disk: USBDisk) {
        guard typed.trimmingCharacters(in: .whitespaces).lowercased() == disk.id else {
            model.errorMessage = String(localized: "No escribiste \(disk.id). No se borró nada.")
            return
        }
        let choice = fs, name = label
        model.perform(String(localized: "Formateando \(disk.id) en \(choice.rawValue)")) {
            try await DiskService.format(disk, as: choice, label: name) { model.append($0) }
        }
    }

    private func mount(_ disk: USBDisk) {
        guard let volume = disk.volumes.first(where: { $0.fileSystem.contains("NTFS") }) else {
            model.errorMessage = String(localized: "Este disco no tiene un volumen NTFS.")
            return
        }
        model.perform(String(localized: "Montando \(volume.device) con escritura")) {
            try await DiskService.verify(disk)
            try await NTFS.mountWritable(device: volume.device, name: volume.name) { model.append($0) }
        }
    }
}

struct NTFSDependencies: View {
    @EnvironmentObject var model: AppModel
    @Binding var tick: Int

    var body: some View {
        SwiftUI.Section("Componentes NTFS") {
            row("mkntfs (formatear)", NTFS.canFormat)
            row("ntfs-3g (copiar archivos)", NTFS.ntfs3g != nil)
            row("macFUSE (copiar archivos)", NTFS.hasFUSE)
            if !NTFS.canWrite {
                Text("Se abrirá Terminal para instalarlos. Después aprueba macFUSE en Ajustes del Sistema y reinicia.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button("Instalar componentes…") { installComponents(model) }
                    Button("Volver a comprobar") { tick += 1 }
                }
            }
        }
        .id(tick)
    }

    private func row(_ name: LocalizedStringKey, _ ok: Bool) -> some View {
        LabeledContent(name) {
            Label(ok ? String(localized: "Disponible") : String(localized: "Falta"), systemImage: ok ? "checkmark.circle.fill" : "xmark.circle")
                .foregroundStyle(ok ? .green : .orange)
        }
    }
}
