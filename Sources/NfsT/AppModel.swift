import AppKit
import SwiftUI
@preconcurrency import UserNotifications

@MainActor
final class AppModel: ObservableObject {
    @Published var disks: [USBDisk] = []
    @Published var selectedID: String?
    @Published var log = ""
    @Published var busy = false
    @Published var status = ""
    @Published var progress: Double?
    @Published var errorMessage: String?
    @Published var stage: PrepareStage?
    @Published var summary: [String]?
    @Published var history = History.load()
    private var task: Task<Void, Never>?
    private var observers: [NSObjectProtocol] = []
    private var timer: Timer?
    private var refreshing = false

    var selected: USBDisk? { disks.first { $0.id == selectedID } }

    init() {
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in await self?.refresh() }
            })
        }
        // Las USB sin formato no generan aviso de montaje.
        timer = Timer.scheduledTimer(withTimeInterval: 4, repeats: true) { [weak self] _ in
            Task { @MainActor in
                if self?.busy == false { await self?.refresh() }
            }
        }
        Task { await refresh() }
    }

    func append(_ text: String) {
        let clean = text.replacingOccurrences(of: "\r", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        if !clean.isEmpty { log += clean + "\n" }
    }

    func refresh() async {
        guard !refreshing else { return }
        refreshing = true
        defer { refreshing = false }
        do {
            let found = try await DiskService.externalDisks()
            if found != disks { disks = found }
            if selected == nil { selectedID = disks.count == 1 ? disks.first?.id : nil }
        } catch { append(error.localizedDescription) }
    }

    /// Ejecuta trabajo fuera del hilo principal mostrando su progreso.
    func track<T: Sendable>(_ work: @escaping @Sendable (@escaping @Sendable (Double, String) -> Void) async throws -> T) async throws -> T {
        progress = 0
        let (stream, continuation) = AsyncStream.makeStream(of: (Double, String).self, bufferingPolicy: .bufferingNewest(1))
        let worker = Task.detached {
            defer { continuation.finish() }
            return try await work { continuation.yield(($0, $1)) }
        }
        return try await withTaskCancellationHandler {
            for await (fraction, name) in stream {
                progress = fraction
                status = name
            }
            return try await worker.value
        } onCancel: { worker.cancel() }
    }

    /// Ejecuta una operación larga, bloqueando la interfaz y guardándola en el historial.
    func perform(_ title: String, _ work: @escaping () async throws -> Void) {
        guard !busy else { return }
        busy = true
        status = title
        let start = log.count
        append("— \(title)")
        let activity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiated, .idleSystemSleepDisabled, .suddenTerminationDisabled], reason: title)
        task = Task {
            var success = false
            do {
                try await work()
                success = true
                status = String(localized: "Listo: \(title)")
            } catch is CancellationError {
                status = String(localized: "Cancelado")
                append(status)
            } catch {
                status = "Error"
                errorMessage = error.localizedDescription
                append(error.localizedDescription)
            }
            ProcessInfo.processInfo.endActivity(activity)
            progress = nil
            busy = false
            history.insert(HistoryEntry(date: .now, title: title, success: success,
                                        details: String(log.dropFirst(start))), at: 0)
            History.save(history)
            notify(title: success ? String(localized: "Terminado") : String(localized: "No se completó"), body: title)
            await refresh()
        }
    }

    func prepare(_ disk: USBDisk, options: PrepareOptions) {
        summary = nil
        stage = .check
        perform(String(localized: "Preparar \(disk.title) para Xbox")) { [self] in
            summary = try await Pipeline.run(disk: disk, options: options, model: self)
        }
    }

    func clearHistory() {
        history = []
        History.save(history)
    }

    func cancel() { task?.cancel() }

    private func notify(title: String, body: String) {
        guard Bundle.main.bundleIdentifier != nil, !NSApp.isActive else { return }
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
        }
    }
}
