import AppKit
import QuickLookThumbnailing

struct ShelfItem: Identifiable, Equatable {
    let id = UUID()
    var url: URL
    /// Finds the file again after it is moved or renamed.
    var bookmark: Data?
    /// Added by itself when a screenshot was taken, not dropped by you.
    var isAutomatic = false
    var name: String { url.lastPathComponent }
}

/// Files parked on the notch. Only references are kept (nothing is copied),
/// and the list survives restarts. Does no work until you use it.
@MainActor
final class ShelfStore: ObservableObject {
    @Published private(set) var items: [ShelfItem] = []
    @Published private(set) var thumbnails: [URL: NSImage] = [:]

    private let defaultsKey = "shelf.bookmarks"
    private let automaticKey = "shelf.automatic" // Matches the bookmarks by position.
    private let oldDefaultsKey = "shelf.paths" // Used up to version 0.1.
    /// Only the latest screenshots stay, so they don't pile up on the shelf.
    static let maxScreenshots = 10
    private static let thumbnailSize = CGSize(width: 48, height: 48)

    init() {
        if let bookmarks = UserDefaults.standard.array(forKey: defaultsKey) as? [Data] {
            var automatic = UserDefaults.standard.array(forKey: automaticKey) as? [Bool] ?? []
            automatic += Array(repeating: false, count: max(bookmarks.count - automatic.count, 0))
            items = zip(bookmarks, automatic).compactMap { data, isAutomatic in
                Self.resolve(data).map { ShelfItem(url: $0, bookmark: data, isAutomatic: isAutomatic) }
            }
        } else if let paths = UserDefaults.standard.stringArray(forKey: oldDefaultsKey) {
            items = paths
                .map { URL(fileURLWithPath: $0) }
                .filter { FileManager.default.fileExists(atPath: $0.path) }
                .map { ShelfItem(url: $0, bookmark: try? $0.bookmarkData()) }
            save()
        }
    }

    /// Where a bookmarked file is now; nil if it was deleted or is in the Trash.
    private static func resolve(_ bookmark: Data) -> URL? {
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: bookmark, options: [.withoutUI, .withoutMounting],
                                 relativeTo: nil, bookmarkDataIsStale: &stale),
              FileManager.default.fileExists(atPath: url.path),
              !url.pathComponents.contains(where: { $0 == ".Trash" || $0 == ".Trashes" })
        else { return nil }
        return url.standardizedFileURL
    }

    // MARK: - Editing

    func add(_ urls: [URL]) {
        var changed = false
        for url in urls where url.isFileURL {
            let file = url.standardizedFileURL
            guard !items.contains(where: { $0.url == file }) else { continue }
            items.append(ShelfItem(url: file, bookmark: try? file.bookmarkData()))
            changed = true
        }
        if changed { save() }
    }

    /// Puts a new screenshot at the front of the shelf.
    func addScreenshot(_ url: URL) {
        let file = url.standardizedFileURL
        guard !items.contains(where: { $0.url == file }) else { return }
        items.insert(ShelfItem(url: file, bookmark: try? file.bookmarkData(), isAutomatic: true), at: 0)
        // Takes older screenshots off the shelf; their files stay where they are.
        for old in items.filter(\.isAutomatic).dropFirst(Self.maxScreenshots) {
            items.removeAll { $0.id == old.id }
            thumbnails[old.url] = nil
        }
        save()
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

    /// True only when the file is certainly not there. Any other problem, such
    /// as macOS withholding folder access, must not empty the shelf.
    private static func isGone(_ url: URL) -> Bool {
        var info = stat()
        return lstat(url.path, &info) != 0 && (errno == ENOENT || errno == ENOTDIR)
    }

    /// Follows files that were moved or renamed since they were shelved, and
    /// drops the ones that were deleted.
    func refreshLocations() {
        let updated: [ShelfItem] = items.compactMap { item in
            if !Self.isGone(item.url) { return item }
            guard let url = item.bookmark.flatMap(Self.resolve) else { return nil }
            var moved = item
            moved.url = url
            return moved
        }
        guard updated != items else { return }
        items = updated
        thumbnails = thumbnails.filter { url, _ in updated.contains { $0.url == url } }
        save()
    }

    private func save() {
        let saved = items.filter { $0.bookmark != nil }
        UserDefaults.standard.set(saved.compactMap(\.bookmark), forKey: defaultsKey)
        UserDefaults.standard.set(saved.map(\.isAutomatic), forKey: automaticKey)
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
    /// other files fall back to their Finder icon. Made when first shown.
    func loadThumbnail(for url: URL) {
        guard thumbnails[url] == nil else { return }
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
