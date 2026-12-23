import AppKit
import ImageIO
import SwiftUI

/// Tracks the system "Now Playing" session (Music, Spotify, browsers, …)
/// through the helper in `Helper/NowPlayingHelper.m`, and sends controls back.
@MainActor
final class NowPlayingService: ObservableObject {
    @Published private(set) var title = ""
    @Published private(set) var artist = ""
    @Published private(set) var album = ""
    @Published private(set) var duration: Double = 0
    @Published private(set) var isPlaying = false
    @Published private(set) var artwork: NSImage?
    @Published private(set) var accentColor: Color = .white
    @Published private(set) var sourceIcon: NSImage?

    /// Repeat settings, numbered the way macOS does.
    enum RepeatMode: Int { case off = 1, one = 2, all = 3 }

    /// Nil when the current player doesn't offer the control.
    @Published private(set) var isShuffling: Bool?
    @Published private(set) var repeatMode: RepeatMode?

    /// Elapsed time is reported as an anchor; the UI extrapolates from it.
    @Published private(set) var elapsedAnchor: Double = 0
    @Published private(set) var anchorDate = Date.now
    private var rate: Double = 1

    private(set) var sourceBundleID: String?
    private var trackKey = ""

    var hasTrack: Bool { !title.isEmpty }

    private var process: Process?
    private var input: FileHandle?
    private var restarts = 0
    private var startedAt = Date.now

    // MARK: - Lifecycle

    func start() {
        guard process == nil,
              let helper = Bundle.main.url(forResource: "libNowPlaying", withExtension: "dylib")
        else { return }

        let script = """
        use DynaLoader;
        my $lib = DynaLoader::dl_load_file($ARGV[0], 0) or die DynaLoader::dl_error();
        my $sym = DynaLoader::dl_find_symbol($lib, "boot_NowPlayingHelper") or die "missing entry point";
        &{DynaLoader::dl_install_xsub("main::np", $sym)}();
        """

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        proc.arguments = ["-e", script, helper.path]

        let stdinPipe = Pipe()
        let stdoutPipe = Pipe()
        proc.standardInput = stdinPipe
        proc.standardOutput = stdoutPipe
        proc.standardError = FileHandle.nullDevice

        let reader = LineReader { [weak self] line in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.apply(line) }
            }
        }
        stdoutPipe.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            // Empty means the helper exited; without this the handler would
            // be called again and again, using a full CPU core.
            if chunk.isEmpty { handle.readabilityHandler = nil } else { reader.consume(chunk) }
        }

        proc.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.helperExited() }
            }
        }

        do {
            try proc.run()
            process = proc
            startedAt = .now
            input = stdinPipe.fileHandleForWriting
        } catch {
            process = nil
        }
    }

    private func helperExited() {
        process = nil
        input = nil
        clearTrack()
        // Give up only if it keeps failing right after starting.
        if Date.now.timeIntervalSince(startedAt) > 60 { restarts = 0 }
        guard restarts < 5 else { return }
        restarts += 1
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            MainActor.assumeIsolated { self?.start() }
        }
    }

    private func clearTrack() {
        title = ""
        artist = ""
        album = ""
        duration = 0
        elapsedAnchor = 0
        isPlaying = false
        isShuffling = nil
        repeatMode = nil
        artwork = nil
        accentColor = .white
        sourceIcon = nil
        sourceBundleID = nil
        trackKey = ""
    }

    // MARK: - Controls

    func togglePlayPause() {
        send("toggle")
        // Respond instantly; the helper confirms a moment later.
        reanchor()
        isPlaying.toggle()
    }

    func next() { send("next") }
    func previous() { send("prev") }

    func toggleShuffle() {
        guard let isShuffling else { return }
        send("shuffle \(isShuffling ? 1 : 3)") // 1 is off, 3 shuffles songs.
        self.isShuffling = !isShuffling
    }

    /// Off, then the whole list, then the current song.
    func cycleRepeat() {
        guard let repeatMode else { return }
        let next: RepeatMode = switch repeatMode {
        case .off: .all
        case .all: .one
        case .one: .off
        }
        send("repeat \(next.rawValue)")
        self.repeatMode = next
    }

    func seek(to seconds: Double) {
        let target = min(max(seconds, 0), duration)
        send("seek \(target)")
        elapsedAnchor = target
        anchorDate = .now
    }

    func openSourceApp() {
        guard let id = sourceBundleID,
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
        else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }

    func elapsed(at date: Date) -> Double {
        var value = elapsedAnchor
        if isPlaying { value += date.timeIntervalSince(anchorDate) * rate }
        return duration > 0 ? min(max(value, 0), duration) : max(value, 0)
    }

    private func send(_ command: String) {
        try? input?.write(contentsOf: Data((command + "\n").utf8))
    }

    private func reanchor() {
        elapsedAnchor = elapsed(at: .now)
        anchorDate = .now
    }

    // MARK: - Updates from the helper

    private func apply(_ line: Data) {
        guard let json = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { return }

        if json["modes"] != nil {
            let shuffling = (json["shuffle"] as? Int).map { $0 > 1 }
            if isShuffling != shuffling { isShuffling = shuffling }
            let mode = (json["repeat"] as? Int).map { RepeatMode(rawValue: $0) ?? .off }
            if repeatMode != mode { repeatMode = mode }
            return
        }

        let newTitle = json["title"] as? String ?? ""
        if title != newTitle { title = newTitle }
        let newArtist = json["artist"] as? String ?? ""
        if artist != newArtist { artist = newArtist }
        let newAlbum = json["album"] as? String ?? ""
        if album != newAlbum { album = newAlbum }
        let newDuration = json["duration"] as? Double ?? 0
        if duration != newDuration { duration = newDuration }

        let playing = json["playing"] as? Bool ?? false
        let reportedRate = json["rate"] as? Double ?? (playing ? 1 : 0)
        rate = reportedRate > 0 ? reportedRate : 1
        elapsedAnchor = json["elapsed"] as? Double ?? 0
        if let ts = json["timestamp"] as? Double {
            anchorDate = Date(timeIntervalSince1970: ts)
        } else {
            anchorDate = .now
        }
        if isPlaying != playing { isPlaying = playing }

        let bundle = json["bundle"] as? String
        if bundle != sourceBundleID {
            sourceBundleID = bundle
            sourceIcon = bundle
                .flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
                .map { NSWorkspace.shared.icon(forFile: $0.path) }
        }

        let key = json["trackKey"] as? String ?? ""
        if let base64 = json["artwork"] as? String, let data = Data(base64Encoded: base64) {
            setArtwork(from: data)
        } else if key != trackKey {
            artwork = nil
            accentColor = .white
        }
        trackKey = key
    }

    /// Keeps only a small thumbnail in memory, never the full-size artwork.
    private func setArtwork(from data: Data) {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let thumb = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceThumbnailMaxPixelSize: 240,
                  kCGImageSourceCreateThumbnailWithTransform: true,
              ] as CFDictionary)
        else {
            artwork = nil
            return
        }
        artwork = NSImage(cgImage: thumb, size: NSSize(width: thumb.width / 2, height: thumb.height / 2))
        accentColor = Self.averageColor(of: thumb)
    }

    /// Average artwork color, brightened so it reads well on the dark notch.
    private static func averageColor(of image: CGImage) -> Color {
        var pixel = [UInt8](repeating: 0, count: 4)
        guard let context = CGContext(
            data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return .white }
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        let color = NSColor(
            red: CGFloat(pixel[0]) / 255, green: CGFloat(pixel[1]) / 255,
            blue: CGFloat(pixel[2]) / 255, alpha: 1
        )
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.usingColorSpace(.deviceRGB)?.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return Color(hue: h, saturation: min(s * 1.2, 0.85), brightness: max(b, 0.85))
    }
}

/// Splits a byte stream into newline-terminated lines (runs on the pipe's queue).
private final class LineReader: @unchecked Sendable {
    private var buffer = Data()
    private let lock = NSLock()
    private let onLine: (Data) -> Void

    init(onLine: @escaping (Data) -> Void) { self.onLine = onLine }

    func consume(_ chunk: Data) {
        guard !chunk.isEmpty else { return }
        lock.lock()
        buffer.append(chunk)
        var lines: [Data] = []
        while let newline = buffer.firstIndex(of: 0x0A) {
            lines.append(buffer[buffer.startIndex..<newline])
            buffer.removeSubrange(buffer.startIndex...newline)
        }
        lock.unlock()
        lines.forEach(onLine)
    }
}
