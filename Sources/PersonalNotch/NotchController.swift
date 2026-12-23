import AppKit
import Combine
import SwiftUI

enum NotchTab: CaseIterable {
    case home, shelf, clipboard

    var symbol: String {
        switch self {
        case .home: "house.fill"
        case .shelf: "tray.fill"
        case .clipboard: "clipboard.fill"
        }
    }

    var title: String {
        switch self {
        case .home: "Home"
        case .shelf: "Shelf"
        case .clipboard: "Clipboard"
        }
    }
}

/// Shared state between the AppKit window controller and the SwiftUI view.
@MainActor
final class NotchViewModel: ObservableObject {
    @Published var isExpanded = false
    @Published var notchSize = CGSize(width: 190, height: 32)
    @Published var tab: NotchTab = .home
    /// The closed notch widens: music playing (art + waveform) and/or Keep Awake (cup).
    @Published var showsLiveActivity = false
    @Published var musicActive = false
    /// A quick note is being typed (the panel holds keyboard focus meanwhile).
    @Published var isTyping = false

    /// Width each side of the notch gains while the live activity shows.
    static let activitySideWidth: CGFloat = 34

    @Published var theme = AppTheme.saved

    let expandedWidth: CGFloat = 980
    var expandedHeight: CGFloat { 177 }

    /// Files are being dragged over the open panel.
    @Published var isDropTargeted = false

    // Set by the controller.
    var collapse: () -> Void = {}
    var dragStarted: () -> Void = {}
    var showMenu: () -> Void = {}
    var beginTyping: () -> Void = {}
    var endTyping: () -> Void = {}
    var dropTargetChanged: (Bool) -> Void = { _ in }
}

/// Invisible view over the notch: opens the panel on hover, and on a file drag.
final class TriggerView: NSView {
    var onDragEnter: () -> Void = {}
    var onDrop: ([URL]) -> Void = { _ in }
    var onClick: () -> Void = {}

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { onClick() }

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        onDragEnter()
        return .copy
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = sender.draggingPasteboard.readObjects(
            forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]
        ) as? [URL] ?? []
        onDrop(urls)
        return !urls.isEmpty
    }
}

/// Transparent, non-activating panel that sits above the menu bar.
final class NotchPanel: NSPanel {
    init() {
        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        appearance = NSAppearance(named: .darkAqua)
    }

    /// Only true while a note is being typed, so the panel never steals
    /// keyboard focus from your apps otherwise.
    var allowsKey = false
    override var canBecomeKey: Bool { allowsKey }
    override var canBecomeMain: Bool { false }

    // Allow the window to sit in the menu bar / notch area.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Lets buttons respond to the first click without activating the app.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Receives enter/exit events for a tracking area. The system only wakes the
/// app when the pointer crosses the area's edge — no per-movement events.
final class HoverTracker: NSResponder {
    var onEnter: () -> Void = {}
    var onExit: () -> Void = {}
    override func mouseEntered(with event: NSEvent) { onEnter() }
    override func mouseExited(with event: NSEvent) { onExit() }
}

@MainActor
final class NotchController {
    private let viewModel = NotchViewModel()
    private let clipboard: ClipboardStore
    private let nowPlaying: NowPlayingService
    private let shelf: ShelfStore
    private let keepAwake: KeepAwake
    private let screenshots: ScreenshotWatcher
    private var subscriptions: Set<AnyCancellable> = []
    /// Runs only while a drag is in progress (drags suppress hover events).
    private var dragWatch: Timer?

    /// Large panel that draws the notch and the expanded UI.
    private let panel = NotchPanel()
    /// Tiny invisible window exactly over the camera housing (dead space,
    /// no menu items live there) that detects the pointer arriving.
    private let trigger = NotchPanel()

    private let triggerTracker = HoverTracker()
    private let panelTracker = HoverTracker()
    private var panelTrackingArea: NSTrackingArea?
    private var collapseWork: DispatchWorkItem?
    private var openWork: DispatchWorkItem?

    /// How long the pointer must rest on the notch before the panel opens, so
    /// sweeping across the menu bar doesn't trigger it. Clicking opens at once.
    private let hoverDelay: TimeInterval = 0.1

    /// Extra room around the expanded panel so its shadow isn't clipped.
    private let shadowMargin: CGFloat = 40

    init(clipboard: ClipboardStore, nowPlaying: NowPlayingService, shelf: ShelfStore,
         calendar: CalendarService, notes: NotesStore, launcher: LauncherStore, keepAwake: KeepAwake,
         screenshots: ScreenshotWatcher) {
        self.clipboard = clipboard
        self.nowPlaying = nowPlaying
        self.shelf = shelf
        self.keepAwake = keepAwake
        self.screenshots = screenshots

        let host = FirstMouseHostingView(rootView: NotchView(
            viewModel: viewModel, clipboard: clipboard, nowPlaying: nowPlaying, shelf: shelf, calendar: calendar,
            notes: notes, launcher: launcher, keepAwake: keepAwake
        ))
        host.sizingOptions = []
        panel.contentView = host
        panel.ignoresMouseEvents = true

        let triggerView = TriggerView()
        triggerView.onDragEnter = { [weak self] in
            MainActor.assumeIsolated { self?.openForDrop() }
        }
        triggerView.onDrop = { [weak self] urls in
            MainActor.assumeIsolated { self?.shelf.add(urls) }
        }
        triggerView.onClick = { [weak self] in
            MainActor.assumeIsolated { self?.setExpanded(true) }
        }
        trigger.contentView = triggerView
        trigger.ignoresMouseEvents = false

        triggerTracker.onEnter = { [weak self] in
            MainActor.assumeIsolated { self?.scheduleOpen() }
        }
        triggerTracker.onExit = { [weak self] in
            MainActor.assumeIsolated { self?.cancelOpen() }
        }
        panelTracker.onEnter = { [weak self] in
            MainActor.assumeIsolated { self?.cancelCollapse() }
        }
        panelTracker.onExit = { [weak self] in
            MainActor.assumeIsolated { self?.scheduleCollapse() }
        }
        viewModel.collapse = { [weak self] in self?.setExpanded(false) }
        viewModel.dragStarted = { [weak self] in self?.watchDrag(collapseWhenOutside: false) }
        viewModel.showMenu = { [weak self] in self?.showAppMenu() }
        viewModel.beginTyping = { [weak self] in self?.beginTyping() }
        viewModel.endTyping = { [weak self] in self?.endTyping() }
        viewModel.dropTargetChanged = { [weak self] targeted in
            guard let self, !targeted, self.dragWatch == nil else { return }
            // A drag left the open panel without dropping.
            self.watchDrag(collapseWhenOutside: true)
        }
    }

    func start() {
        layout()

        // Widen the closed notch while something is playing or Keep Awake is on.
        nowPlaying.$isPlaying
            .combineLatest(nowPlaying.$title, keepAwake.$isOn)
            .map { playing, title, awake in (music: playing && !title.isEmpty, awake: awake) }
            .removeDuplicates { $0 == $1 }
            .sink { [weak self] state in
                guard let self else { return }
                withAnimation(.spring(response: 0.45, dampingFraction: 0.8)) {
                    self.viewModel.musicActive = state.music
                    self.viewModel.showsLiveActivity = state.music || state.awake
                }
                self.positionTrigger()
            }
            .store(in: &subscriptions)

        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.layout() }
        }

        // Clicking into another app while typing a note ends typing, so the
        // panel can't get stuck open.
        NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification, object: panel, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.endTyping() }
        }

        // Menus (gear and right-click) swallow hover events: hold the panel
        // open while one is up, then check where the pointer ended up.
        NotificationCenter.default.addObserver(
            forName: NSMenu.didBeginTrackingNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.isMenuOpen = true
                self?.cancelCollapse()
            }
        }
        NotificationCenter.default.addObserver(
            forName: NSMenu.didEndTrackingNotification, object: nil, queue: .main
        ) { [weak self] _ in
            // After the chosen item's action has run.
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.isMenuOpen = false
                    self?.collapseIfPointerLeft()
                }
            }
        }
    }

    // MARK: - Geometry

    /// Prefer the built-in display with a notch; fall back to the main screen.
    private func notchScreen() -> NSScreen? {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main
    }

    private func layout() {
        guard let screen = notchScreen() else { return }

        if screen.safeAreaInsets.top > 0,
           let left = screen.auxiliaryTopLeftArea,
           let right = screen.auxiliaryTopRightArea {
            viewModel.notchSize = CGSize(
                width: screen.frame.width - left.width - right.width,
                height: screen.safeAreaInsets.top
            )
        } else {
            // No notch: emulate one at the top of the screen.
            let menuBarHeight = max(screen.frame.maxY - screen.visibleFrame.maxY, 24)
            viewModel.notchSize = CGSize(width: 190, height: menuBarHeight)
        }

        self.screen = screen
        let width = viewModel.expandedWidth + shadowMargin * 2
        let height = viewModel.expandedHeight + shadowMargin
        panel.setFrame(
            NSRect(x: screen.frame.midX - width / 2, y: screen.frame.maxY - height, width: width, height: height),
            display: true
        )
        positionTrigger()

        trigger.orderFrontRegardless()
        panel.orderFrontRegardless() // Above the trigger, so it owns the area while open.
    }

    private var screen: NSScreen?

    /// The hover trigger covers the notch, plus the live-activity wings when shown.
    private func positionTrigger() {
        guard let screen else { return }
        let notch = viewModel.notchSize
        let width = notch.width + (viewModel.showsLiveActivity ? NotchViewModel.activitySideWidth * 2 : 0)
        trigger.setFrame(
            NSRect(x: screen.frame.midX - width / 2, y: screen.frame.maxY - notch.height,
                   width: width, height: notch.height),
            display: false
        )
        if let view = trigger.contentView {
            view.trackingAreas.forEach(view.removeTrackingArea)
            view.addTrackingArea(NSTrackingArea(
                rect: view.bounds,
                options: [.mouseEnteredAndExited, .activeAlways],
                owner: triggerTracker
            ))
        }
    }

    /// The expanded panel plus a little slack, in the panel view's coordinates.
    private func expandedZone(in view: NSView) -> NSRect {
        let inWindow = NSRect(
            x: shadowMargin,
            y: panel.frame.height - viewModel.expandedHeight,
            width: viewModel.expandedWidth,
            height: viewModel.expandedHeight
        ).insetBy(dx: -16, dy: -16)
        return view.convert(inWindow, from: nil)
    }

    // MARK: - Typing a quick note

    /// Lets the panel take keyboard focus (without activating the app) and
    /// keeps it open while typing.
    private func beginTyping() {
        cancelCollapse()
        viewModel.isTyping = true
        panel.allowsKey = true
        panel.makeKey()
    }

    /// Gives keyboard focus back to the app you were using.
    private func endTyping() {
        guard viewModel.isTyping else { return }
        viewModel.isTyping = false
        panel.allowsKey = false
        if panel.isKeyWindow {
            panel.orderOut(nil)
            panel.orderFrontRegardless()
        }
        collapseIfPointerLeft()
    }

    /// Re-syncs with the pointer after something that suppressed hover events.
    private func collapseIfPointerLeft() {
        guard viewModel.isExpanded, !viewModel.isTyping, !isMenuOpen else { return }
        if expandedScreenZone.contains(NSEvent.mouseLocation) {
            resetPanelTracking()
        } else {
            setExpanded(false)
        }
    }

    // MARK: - App menu (gear button)

    private var isMenuOpen = false

    /// Pause / clear clipboard history and quit. Shown from the notch so the
    /// app needs no menu bar icon.
    private func showAppMenu() {
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.addItem(MenuAction(clipboard.isPaused ? "Resume Clipboard History" : "Pause Clipboard History") {
            [weak self] in self?.clipboard.isPaused.toggle()
        })
        menu.addItem(MenuAction("Clear Clipboard History") {
            [weak self] in self?.clipboard.clearAll(includingPinned: true)
        })
        menu.addItem(.separator())
        let themes = NSMenu()
        for theme in AppTheme.allCases {
            let item = MenuAction(theme.title) { [weak self] in self?.setTheme(theme) }
            item.state = viewModel.theme == theme ? .on : .off
            themes.addItem(item)
        }
        let themeItem = NSMenuItem(title: "Theme", action: nil, keyEquivalent: "")
        themeItem.submenu = themes
        menu.addItem(themeItem)
        menu.addItem(.separator())
        let toShelf = MenuAction("Add New Screenshots to Shelf") { [weak self] in
            self?.screenshots.isEnabled.toggle()
        }
        toShelf.state = screenshots.isEnabled ? .on : .off
        menu.addItem(toShelf)
        if screenshots.isEnabled && screenshots.isDenied {
            menu.addItem(MenuAction("Allow Access to the Screenshots Folder…") { [weak self] in
                self?.screenshots.openPrivacySettings()
            })
        }
        menu.addItem(.separator())
        let loginItem = MenuAction("Open at Login") { LoginItem.setEnabled(!LoginItem.isEnabled) }
        loginItem.state = LoginItem.isEnabled ? .on : .off
        menu.addItem(loginItem)
        menu.addItem(.separator())
        menu.addItem(MenuAction("Quit Personal Notch") { NSApp.terminate(nil) })

        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    private func setTheme(_ theme: AppTheme) {
        guard viewModel.theme != theme else { return }
        AppTheme.saved = theme
        withAnimation(.smooth(duration: 0.3)) { viewModel.theme = theme }
    }

    // MARK: - Drag and drop

    /// A file drag reached the notch: open straight to the shelf.
    private func openForDrop() {
        if viewModel.tab != .shelf {
            withAnimation(.snappy(duration: 0.25)) { viewModel.tab = .shelf }
        }
        setExpanded(true)
        watchDrag(collapseWhenOutside: true)
    }

    /// While dragging, the system sends no hover events, so check the pointer
    /// a few times a second until the drag ends — then close if it's gone.
    /// Dragging *in* closes as soon as the pointer leaves; dragging a file
    /// *out* keeps the panel (the drag source) open until the drop.
    private func watchDrag(collapseWhenOutside: Bool) {
        dragWatch?.invalidate()
        var outsideSince: Date?
        let timer = Timer(timeInterval: 0.15, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self, self.viewModel.isExpanded else { timer.invalidate(); return }
                let inside = self.expandedScreenZone.contains(NSEvent.mouseLocation)
                let dragging = NSEvent.pressedMouseButtons & 1 != 0

                if !dragging {
                    timer.invalidate()
                    self.dragWatch = nil
                    if inside { self.resetPanelTracking() } else { self.setExpanded(false) }
                } else if collapseWhenOutside && !inside {
                    let since = outsideSince ?? .now
                    outsideSince = since
                    if Date.now.timeIntervalSince(since) > 0.3 {
                        timer.invalidate()
                        self.dragWatch = nil
                        self.setExpanded(false)
                    }
                } else {
                    outsideSince = nil
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        dragWatch = timer
    }

    private var expandedScreenZone: NSRect {
        guard let screen else { return .zero }
        return NSRect(
            x: screen.frame.midX - viewModel.expandedWidth / 2,
            y: screen.frame.maxY - viewModel.expandedHeight,
            width: viewModel.expandedWidth,
            height: viewModel.expandedHeight + 10
        ).insetBy(dx: -16, dy: -16)
    }

    // MARK: - Expand / collapse

    private func removePanelTracking() {
        if let area = panelTrackingArea { panel.contentView?.removeTrackingArea(area) }
        panelTrackingArea = nil
    }

    /// Watches for the pointer leaving the open panel. The pointer is already
    /// inside when this is set up, so the first event we get is it leaving.
    private func resetPanelTracking() {
        removePanelTracking()
        guard let view = panel.contentView else { return }
        let area = NSTrackingArea(
            rect: expandedZone(in: view),
            options: [.mouseEnteredAndExited, .activeAlways, .assumeInside],
            owner: panelTracker
        )
        view.addTrackingArea(area)
        panelTrackingArea = area
    }

    private func scheduleOpen() {
        if viewModel.isExpanded { cancelCollapse(); return }
        guard openWork == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.openWork = nil
                // Slack because the pointer can sit exactly on the screen's top edge.
                guard self.trigger.frame.insetBy(dx: -2, dy: -2).contains(NSEvent.mouseLocation) else { return }
                self.setExpanded(true)
            }
        }
        openWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + hoverDelay, execute: work)
    }

    private func cancelOpen() {
        openWork?.cancel()
        openWork = nil
    }

    private func cancelCollapse() {
        collapseWork?.cancel()
        collapseWork = nil
    }

    private func scheduleCollapse() {
        guard viewModel.isExpanded, collapseWork == nil, !isMenuOpen, !viewModel.isTyping else { return }
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.setExpanded(false) }
        }
        collapseWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: work)
    }

    private func setExpanded(_ expanded: Bool) {
        cancelOpen()
        cancelCollapse()
        guard viewModel.isExpanded != expanded else { return }
        if !expanded && viewModel.isTyping {
            viewModel.isTyping = false
            panel.allowsKey = false
            if panel.isKeyWindow {
                panel.orderOut(nil)
                panel.orderFrontRegardless()
            }
        }

        panel.ignoresMouseEvents = !expanded
        if expanded {
            resetPanelTracking()
        } else {
            removePanelTracking()
            dragWatch?.invalidate()
            dragWatch = nil
        }

        if expanded {
            screenshots.retryIfDenied()
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }

        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let animation: Animation = reduceMotion
            ? .easeInOut(duration: 0.18)
            : (expanded
                ? .spring(response: 0.42, dampingFraction: 0.78)
                : .spring(response: 0.34, dampingFraction: 0.9))
        withAnimation(animation) {
            viewModel.isExpanded = expanded
        }
    }
}

/// A menu item that runs a closure.
final class MenuAction: NSMenuItem {
    private let handler: () -> Void

    init(_ title: String, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    @objc private func run() { handler() }
}
