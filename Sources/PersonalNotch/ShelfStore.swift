import AppKit
import QuickLookThumbnailing

struct ShelfItem: Identifiable, Equatable {
    let id = UUID()
    let url: URL
    var name: String { url.lastPathComponent }
}

/// Files parked on the notch. Only references are kept (nothing is copied),
/// and the list survives restarts. Does no work until you use it.
@MainActor
final class ShelfStore: ObservableObject {
    @Published private(set) var items: [ShelfItem] = []
    @Published private(set) var thumbnails: [URL: NSImage] = [:]

    private let defaultsKey = "shelf.paths"
    private static let thumbnailSize = CGSize(width: 48, height: 48)

    init() {
        let paths = UserDefaults.standard.stringArray(forKey: defaultsKey) ?? []
        items = paths
            .map { URL(fileURLWithPath: $0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
            .map { ShelfItem(url: $0) }
        items.forEach { makeThumbnail(for: $0.url) }
    }

    // MARK: - Editing

    func add(_ urls: [URL]) {
        var changed = false
        for url in urls where url.isFileURL {
            let file = url.standardizedFileURL
            guard !items.contains(where: { $0.url == file }) else { continue }
            items.append(ShelfItem(url: file))
            makeThumbnail(for: file)
            changed = true
        }
        if changed { save() }
    }

    func remove(_ item: ShelfItem) {
        items.removeAll { $0.id == item.id }
        thumbnails[item.url] = nil
        save()
    }

    func clear() {
        items.removeAll()
        thumbnails.removeAll()
        save()
    }

    /// Drops entries whose file was moved or deleted since it was shelved.
    func pruneMissing() {
        let missing = items.filter { !FileManager.default.fileExists(atPath: $0.url.path) }
        guard !missing.isEmpty else { return }
        missing.forEach { thumbnails[$0.url] = nil }
        items.removeAll { item in missing.contains(where: { $0.id == item.id }) }
        save()
    }

    private func save() {
        UserDefaults.standard.set(items.map(\.url.path), forKey: defaultsKey)
    }

    // MARK: - Actions

    func open(_ item: ShelfItem) {
        NSWorkspace.shared.open(item.url)
    }

    func reveal(_ item: ShelfItem) {
        NSWorkspace.shared.activateFileViewerSelecting([item.url])
    }

    func copyPath(_ item: ShelfItem) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(item.url.path, forType: .string)
    }

    func airDrop(_ items: [ShelfItem]) {
        guard !items.isEmpty, let service = NSSharingService(named: .sendViaAirDrop) else { return }
        NSApp.activate()
        service.perform(withItems: items.map(\.url))
    }

    // MARK: - Icons

    func icon(for url: URL) -> NSImage {
        thumbnails[url] ?? NSWorkspace.shared.icon(forFile: url.path)
    }

    /// One small Quick Look preview per file (images, PDFs, videos…);
    /// other files fall back to their Finder icon.
    private func makeThumbnail(for url: URL) {
        let request = QLThumbnailGenerator.Request(
            fileAt: url, size: Self.thumbnailSize, scale: 2, representationTypes: .thumbnail
        )
        QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { [weak self] rep, _ in
            guard let cgImage = rep?.cgImage else { return }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, self.items.contains(where: { $0.url == url }) else { return }
                    self.thumbnails[url] = NSImage(cgImage: cgImage, size: Self.thumbnailSize)
                }
            }
        }
    }
}
