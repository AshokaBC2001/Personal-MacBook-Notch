import AppKit
import UniformTypeIdentifiers

/// Notices new screenshots and hands them over. Event-driven: the system wakes
/// it only when something changes in the folder where macOS saves screenshots.
@MainActor
final class ScreenshotWatcher: NSObject {
    /// Called with each new screenshot file.
    var onScreenshot: (URL) -> Void = { _ in }

    /// Called when anything in the folder changed, such as a deleted screenshot.
    var onFolderChange: () -> Void = {}

    /// macOS refused access to the screenshots folder (Privacy & Security).
    private(set) var isDenied = false

    var isEnabled: Bool {
        get { defaults.object(forKey: enabledKey) as? Bool ?? true }
        set {
            defaults.set(newValue, forKey: enabledKey)
            newValue ? watch() : stop()
        }
    }

    private let defaults = UserDefaults.standard
    private let enabledKey = "screenshots.addToShelf"
    private let captureSettings: UserDefaults?
    private let fallbackFolder: URL
    private var source: DispatchSourceFileSystemObject?
    /// Changes on every start and stop, so a late answer from `open` is ignored.
    private var generation = 0
    private var scanWork: [DispatchWorkItem] = []
    private var startedAt = Date.now
    /// Files already handed over, so one removed from the shelf stays removed.
    private var handled: Set<UInt64> = []

    /// Folder access happens here: the first one can wait on a permission prompt.
    private let queue = DispatchQueue(label: "screenshots", qos: .utility)

    init(settingsDomain: String = "com.apple.screencapture",
         fallbackFolder: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop")) {
        captureSettings = UserDefaults(suiteName: settingsDomain)
        self.fallbackFolder = fallbackFolder
        super.init()
    }

    func start() {
        // Follow along if the save location is changed in the Screenshot app.
        captureSettings?.addObserver(self, forKeyPath: "location", options: [], context: nil)
        if isEnabled { watch() }
    }

    nonisolated override func observeValue(forKeyPath keyPath: String?, of object: Any?,
                                           change: [NSKeyValueChangeKey: Any]?, context: UnsafeMutableRawPointer?) {
        DispatchQueue.main.async {
            MainActor.assumeIsolated { if self.isEnabled { self.watch() } }
        }
    }

    /// Where macOS saves screenshots: the chosen folder, or the Desktop.
    private var folder: URL {
        if let path = captureSettings?.string(forKey: "location"), !path.isEmpty {
            let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
            if (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true { return url }
        }
        return fallbackFolder
    }

    /// Starts watching if access was granted in System Settings since last time.
    func retryIfDenied() {
        if isEnabled && isDenied { watch() }
    }

    private func watch() {
        stop()
        startedAt = .now
        let path = folder.path, current = generation
        // Opening the folder can show the permission prompt and wait for the
        // answer, so it must never happen on the main thread.
        queue.async { [weak self] in
            let descriptor = open(path, O_EVTONLY)
            let denied = descriptor < 0 && (errno == EPERM || errno == EACCES)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, self.generation == current else {
                        if descriptor >= 0 { close(descriptor) }
                        return
                    }
                    self.isDenied = denied
                    if descriptor >= 0 { self.observe(descriptor) }
                }
            }
        }
    }

    private func observe(_ descriptor: Int32) {
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor, eventMask: [.write, .delete, .rename], queue: .main
        )
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                guard let self, let source = self.source else { return }
                if source.data.contains(.write) {
                    self.scheduleScans()
                } else {
                    self.watch() // The folder itself was moved or deleted.
                }
            }
        }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        self.source = source
        scan() // Catches anything taken while the permission prompt was up.
    }

    private func stop() {
        generation += 1
        source?.cancel()
        source = nil
        scanWork.forEach { $0.cancel() }
        scanWork = []
    }

    /// The file appears first and is marked as a screenshot a moment later,
    /// so look soon and once more shortly after.
    private func scheduleScans() {
        scanWork.forEach { $0.cancel() }
        scanWork = [0.25, 1.5].map { delay in
            let work = DispatchWorkItem { [weak self] in
                MainActor.assumeIsolated {
                    self?.onFolderChange()
                    self?.scan()
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
            return work
        }
    }

    private func scan() {
        let folder = folder, since = max(startedAt, .now.addingTimeInterval(-60))
        queue.async { [weak self] in
            let result = Result { try Self.screenshots(in: folder, since: since) }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, self.isEnabled else { return }
                    switch result {
                    case .success(let found):
                        self.isDenied = false
                        for file in found where self.handled.insert(file.id).inserted {
                            self.onScreenshot(file.url)
                        }
                    case .failure(let error):
                        self.isDenied = (error as? CocoaError)?.code == .fileReadNoPermission
                    }
                }
            }
        }
    }

    /// Image files created since `since` that macOS marked as screen captures,
    /// oldest first.
    private nonisolated static func screenshots(in folder: URL, since: Date) throws -> [(id: UInt64, url: URL)] {
        let keys: Set<URLResourceKey> = [.creationDateKey, .contentTypeKey, .fileIdentifierKey]
        return try FileManager.default
            .contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)
            .compactMap { url -> (id: UInt64, url: URL, created: Date)? in
                guard let values = try? url.resourceValues(forKeys: keys),
                      let created = values.creationDate, created >= since,
                      let type = values.contentType, type.conforms(to: .image) || type.conforms(to: .pdf),
                      let id = values.fileIdentifier,
                      getxattr(url.path, "com.apple.metadata:kMDItemIsScreenCapture", nil, 0, 0, 0) > 0
                else { return nil }
                return (id, url, created)
            }
            .sorted { $0.created < $1.created }
            .map { ($0.id, $0.url) }
    }

    func openPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders") {
            NSWorkspace.shared.open(url)
        }
    }
}
