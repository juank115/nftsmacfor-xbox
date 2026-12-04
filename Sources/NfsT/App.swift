import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var model: AppModel?

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    @MainActor
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard model?.busy == true else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = String(localized: "Hay una operación en curso")
        alert.informativeText = String(localized: "Salir ahora puede dejar la USB incompleta.")
        alert.addButton(withTitle: String(localized: "Seguir trabajando"))
        alert.addButton(withTitle: String(localized: "Salir"))
        return alert.runModal() == .alertFirstButtonReturn ? .terminateCancel : .terminateNow
    }
}

@main
struct NfsTApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel()

    var body: some Scene {
        Window("NfsT", id: "main") {
            RootView()
                .environmentObject(model)
                .frame(minWidth: 880, minHeight: 640)
                .onAppear { delegate.model = model }
        }
    }
}

enum Page: String, CaseIterable, Identifiable {
    case prepare, format, copy, history
    var id: String { rawValue }
    var title: String {
        switch self {
        case .prepare: return String(localized: "Preparar Xbox")
        case .format: return String(localized: "Formatear")
        case .copy: return String(localized: "Copiar juegos")
        case .history: return String(localized: "Historial")
        }
    }
    var icon: String {
        switch self {
        case .prepare: return "wand.and.stars"
        case .format: return "externaldrive.badge.xmark"
        case .copy: return "square.and.arrow.down.on.square"
        case .history: return "clock.arrow.circlepath"
        }
    }
}

struct RootView: View {
    @EnvironmentObject var model: AppModel
    @State private var page: Page = .prepare

    var body: some View {
        NavigationSplitView {
            List(selection: Binding(get: { page }, set: { page = $0 ?? page })) {
                ForEach(Page.allCases) { Label($0.title, systemImage: $0.icon).tag($0) }
            }
            .safeAreaInset(edge: .bottom) { DiskPicker().padding(10) }
            .navigationSplitViewColumnWidth(min: 210, ideal: 230)
        } detail: {
            VStack(spacing: 0) {
                Group {
                    switch page {
                    case .prepare: WizardView()
                    case .format: FormatView()
                    case .copy: XboxView()
                    case .history: HistoryView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                Divider()
                StatusBar()
            }
            .navigationTitle(page.title)
        }
        .alert("No se pudo completar", isPresented: Binding(
            get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(model.errorMessage ?? "") }
    }
}

struct DiskPicker: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Discos externos").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button { Task { await model.refresh() } } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.borderless)
                    .help("Actualizar lista")
            }
            ForEach(model.disks) { disk in
                Button { model.selectedID = disk.id } label: {
                    HStack {
                        Image(systemName: "externaldrive.fill")
                        VStack(alignment: .leading) {
                            Text(disk.title).lineLimit(1)
                            Text("\(disk.sizeText) · \(disk.id)").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if model.selectedID == disk.id { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) }
                    }
                    .padding(8)
                    .background(model.selectedID == disk.id ? Color.green.opacity(0.15) : Color.secondary.opacity(0.08),
                                in: RoundedRectangle(cornerRadius: 8))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            if model.disks.isEmpty { Text("Conecta una USB").foregroundStyle(.secondary) }
        }
        .disabled(model.busy)
    }
}

struct StatusBar: View {
    @EnvironmentObject var model: AppModel
    @State private var showLog = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                if model.busy && model.progress == nil { ProgressView().controlSize(.small) }
                Text(model.status).lineLimit(1).truncationMode(.middle)
                Spacer()
                if model.busy { Button("Cancelar") { model.cancel() } }
                Toggle("Registro", isOn: $showLog).toggleStyle(.button)
            }
            if let p = model.progress { ProgressView(value: min(p, 1)) }
            if showLog {
                ScrollView {
                    Text(model.log).font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: 120).defaultScrollAnchor(.bottom)
            }
        }
        .padding(10)
    }
}
