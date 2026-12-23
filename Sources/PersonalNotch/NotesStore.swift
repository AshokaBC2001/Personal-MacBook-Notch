import AppKit

struct QuickNote: Identifiable, Codable, Equatable {
    var id = UUID()
    var text: String
    var createdAt = Date.now
    var isDone = false
}

/// Quick notes, saved on this Mac only (a small list in the app's preferences).
@MainActor
final class NotesStore: ObservableObject {
    @Published private(set) var notes: [QuickNote] = []

    /// Text typed but not saved yet. Survives the panel closing.
    @Published var draft = ""

    private let defaultsKey = "notes.items"
    private static let maxNotes = 100

    /// Open notes first (newest on top), then finished ones.
    var displayNotes: [QuickNote] {
        notes.filter { !$0.isDone } + notes.filter(\.isDone)
    }

    var hasDone: Bool { notes.contains(where: \.isDone) }

    init() {
        if let data = UserDefaults.standard.data(forKey: defaultsKey),
           let saved = try? JSONDecoder().decode([QuickNote].self, from: data) {
            notes = saved
        }
    }

    func add(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        notes.insert(QuickNote(text: trimmed), at: 0)
        // Over the limit, let go of the oldest finished note before any open one.
        while notes.count > Self.maxNotes {
            notes.remove(at: notes.lastIndex(where: \.isDone) ?? notes.count - 1)
        }
        save()
    }

    func toggleDone(_ note: QuickNote) {
        guard let index = notes.firstIndex(where: { $0.id == note.id }) else { return }
        notes[index].isDone.toggle()
        save()
    }

    func delete(_ note: QuickNote) {
        notes.removeAll { $0.id == note.id }
        save()
    }

    func copy(_ note: QuickNote) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(note.text, forType: .string)
    }

    func clearDone() {
        notes.removeAll(where: \.isDone)
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(notes) {
            UserDefaults.standard.set(data, forKey: defaultsKey)
        }
    }
}
