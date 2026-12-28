import Foundation

/// What the app hands to the widgets, through the shared App Group folder.
struct WidgetSnapshot: Codable, Equatable {
    struct Item: Codable, Equatable, Identifiable {
        var id: String
        var title: String
        var start: Date
        var end: Date
        var tint: String
        var isTask: Bool
    }
    struct Progress: Codable, Equatable { var done: Int; var total: Int }

    var items: [Item] = []
    var progress: [String: Progress] = [:]
    var streak = 0

    func upcoming(after date: Date) -> [Item] {
        items.filter { $0.end > date && DayMath.key($0.start) <= DayMath.key(date) }.sorted { $0.start < $1.start }
    }
    func progress(on date: Date) -> Progress { progress[DayMath.key(date)] ?? Progress(done: 0, total: 0) }

    private static var file: URL? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "DayflowAppGroup") as? String else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?.appendingPathComponent("widget.json")
    }
    static func load() -> WidgetSnapshot? {
        guard let file, let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }
    func save() {
        guard let file = Self.file, let data = try? JSONEncoder().encode(self) else { return }
        try? data.write(to: file, options: .atomic)
    }
}
