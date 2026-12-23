import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let clipboard = ClipboardStore()
    private let nowPlaying = NowPlayingService()
    private let shelf = ShelfStore()
    private let calendar = CalendarService()
    private let notes = NotesStore()
    private let launcher = LauncherStore()
    private let keepAwake = KeepAwake()
    private let screenshots = ScreenshotWatcher()
    private var notch: NotchController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        clipboard.start()
        nowPlaying.start()
        calendar.start()
        let controller = NotchController(clipboard: clipboard, nowPlaying: nowPlaying, shelf: shelf,
                                         calendar: calendar, notes: notes, launcher: launcher,
                                         keepAwake: keepAwake, screenshots: screenshots)
        controller.start()
        notch = controller
        screenshots.onScreenshot = { [weak self] url in self?.shelf.addScreenshot(url) }
        screenshots.onFolderChange = { [weak self] in self?.shelf.refreshLocations() }
        screenshots.start()
        LoginItem.enableOnFirstInstall()
    }
}
