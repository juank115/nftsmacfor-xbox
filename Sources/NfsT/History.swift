import Foundation

struct HistoryEntry: Codable, Identifiable {
    var id = UUID()
    let date: Date
    let title: String
    let success: Bool
    let details: String
}

enum History {
    static var file: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("NfsT/historial.json")
    }

    static func load() -> [HistoryEntry] {
        guard let data = try? Data(contentsOf: file) else { return [] }
        return (try? JSONDecoder().decode([HistoryEntry].self, from: data)) ?? []
    }

    static func save(_ entries: [HistoryEntry]) {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(Array(entries.prefix(100))).write(to: file, options: .atomic)
    }

    static func export(_ entries: [HistoryEntry]) -> String {
        entries.map {
            "[\($0.date.formatted(date: .abbreviated, time: .standard))] \($0.success ? "OK" : "ERROR") \($0.title)\n\($0.details)"
        }.joined(separator: "\n\n")
    }
}
