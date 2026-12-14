import AppKit

// Writing to the helper after it exits must not kill the app.
signal(SIGPIPE, SIG_IGN)

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory) // No Dock or menu bar icon; lives in the notch.
    app.run()
}
