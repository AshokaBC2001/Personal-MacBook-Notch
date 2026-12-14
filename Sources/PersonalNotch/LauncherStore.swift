import AppKit
import UniformTypeIdentifiers

struct LauncherApp: Identifiable, Equatable {
    let url: URL
    var id: String { url.path }
    var name: String { FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "") }
}

/// Favourite apps shown as an icon grid. Saved as a list of paths.
@MainActor
final class LauncherStore: ObservableObject {
    @Published private(set) var apps: [LauncherApp] = []

    private let defaultsKey = "launcher.paths"
    private var iconCache: [URL: NSImage] = [:]

    private static let defaultBundleIDs = [
        "com.apple.Safari", "com.apple.mail", "com.apple.Notes", "com.apple.MobileSMS",
    ]

    init() {
        if let paths = UserDefaults.standard.stringArray(forKey: defaultsKey) {
            apps = paths
                .map { URL(fileURLWithPath: $0) }
                .filter { FileManager.default.fileExists(atPath: $0.path) }
                .map { LauncherApp(url: $0) }
        } else {
            apps = Self.defaultBundleIDs
                .compactMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
                .map { LauncherApp(url: $0) }
        }
    }

    // MARK: - Editing

    /// Lets you pick apps from the Applications folder.
    func chooseApps() {
        let panel = NSOpenPanel()
        panel.title = "Add to Launcher"
        panel.prompt = "Add"
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        NSApp.activate()
        panel.begin { [weak self] response in
            guard response == .OK else { return }
            let urls = panel.urls
            MainActor.assumeIsolated { self?.add(urls) }
        }
    }

    func add(_ urls: [URL]) {
        for url in urls where url.pathExtension == "app" {
            let app = LauncherApp(url: url.standardizedFileURL)
            if !apps.contains(app) { apps.append(app) }
        }
        save()
    }

    func remove(_ app: LauncherApp) {
        apps.removeAll { $0 == app }
        iconCache[app.url] = nil
        save()
    }

    func move(_ app: LauncherApp, by offset: Int) {
        guard let index = apps.firstIndex(of: app) else { return }
        let target = index + offset
        guard apps.indices.contains(target) else { return }
        apps.swapAt(index, target)
        save()
    }

    private func save() {
        UserDefaults.standard.set(apps.map(\.url.path), forKey: defaultsKey)
    }

    // MARK: - Use

    func open(_ app: LauncherApp) {
        NSWorkspace.shared.openApplication(at: app.url, configuration: .init())
    }

    func icon(for app: LauncherApp) -> NSImage {
        if let cached = iconCache[app.url] { return cached }
        let icon = NSWorkspace.shared.icon(forFile: app.url.path)
        iconCache[app.url] = icon
        return icon
    }
}
