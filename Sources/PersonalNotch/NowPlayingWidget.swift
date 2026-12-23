import AppKit
import SwiftUI

struct NowPlayingWidget: View {
    @ObservedObject var service: NowPlayingService

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            artwork

            VStack(alignment: .leading, spacing: 0) {
                Text(service.hasTrack ? service.title : "Not Playing")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .help(service.title)
                Text(subtitle)
                    .font(.system(size: 14))
                    .foregroundStyle(.ink(0.55))
                    .lineLimit(1)
                    .padding(.top, 3)
                    .help(service.hasTrack ? subtitle : "")

                Spacer(minLength: 8)

                ProgressScrubber(service: service)

                controls
                    .padding(.top, 6)
            }
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var subtitle: String {
        guard service.hasTrack else { return "Play a song or video" }
        return service.artist.isEmpty ? service.album : service.artist
    }

    private var artwork: some View {
        ZStack(alignment: .bottomTrailing) {
            ArtworkView(image: service.artwork, size: 125, radius: 32)
                .scaleEffect(service.isPlaying || !service.hasTrack ? 1 : 0.94)
                .animation(.spring(response: 0.4, dampingFraction: 0.7), value: service.isPlaying)

            if let icon = service.sourceIcon {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: 26, height: 26)
                    .shadow(color: .black.opacity(0.4), radius: 3, y: 1)
                    .offset(x: 5, y: 5)
            }
        }
        .padding(.bottom, -4) // 14 pt from the panel's edge below, as at the side.
        .contentShape(Rectangle())
        .onTapGesture { service.openSourceApp() }
        .help(service.sourceIcon == nil ? "" : "Open player")
    }

    private var controls: some View {
        // Shuffle and repeat appear only when the player offers them.
        let hasModes = service.hasTrack && (service.isShuffling != nil || service.repeatMode != nil)
        let skipSize: CGFloat = hasModes ? 15 : 17

        return HStack(spacing: 0) {
            if hasModes {
                shuffleButton
                Spacer(minLength: 0)
            }
            MediaButton(symbol: "backward.fill", size: skipSize, label: "Previous") { service.previous() }
            Spacer(minLength: 0)
            MediaButton(symbol: service.isPlaying ? "pause.fill" : "play.fill", size: hasModes ? 24 : 26,
                        label: service.isPlaying ? "Pause" : "Play") { service.togglePlayPause() }
            Spacer(minLength: 0)
            MediaButton(symbol: "forward.fill", size: skipSize, label: "Next") { service.next() }
            if hasModes {
                Spacer(minLength: 0)
                repeatButton
            }
        }
        .frame(height: 36) // The same with and without shuffle and repeat.
        .disabled(!service.hasTrack)
        .opacity(service.hasTrack ? 1 : 0.4)
    }

    @ViewBuilder
    private var shuffleButton: some View {
        if let isOn = service.isShuffling {
            ModeButton(symbol: "shuffle", isOn: isOn, label: isOn ? "Shuffle is on" : "Shuffle is off") {
                service.toggleShuffle()
            }
        } else {
            Color.clear.frame(width: ModeButton.size, height: ModeButton.size)
        }
    }

    @ViewBuilder
    private var repeatButton: some View {
        if let mode = service.repeatMode {
            ModeButton(symbol: mode == .one ? "repeat.1" : "repeat", isOn: mode != .off,
                       label: mode == .off ? "Repeat is off" : (mode == .one ? "Repeating this song" : "Repeating all")) {
                service.cycleRepeat()
            }
        } else {
            Color.clear.frame(width: ModeButton.size, height: ModeButton.size)
        }
    }
}

/// Shuffle / repeat: bright with a small dot while on, dimmed while off.
struct ModeButton: View {
    static let size: CGFloat = 22

    let symbol: String
    let isOn: Bool
    let label: String
    let action: () -> Void

    @Environment(\.theme) private var theme
    @ViewState private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
                // Dims the view, not the colour: the repeat symbol ignores a
                // translucent colour and would look on when it's off.
                .opacity(isOn ? 1 : (isHovering ? 0.75 : (theme == .glass ? 0.6 : 0.45)))
                .frame(width: Self.size, height: Self.size)
                .background(Circle().fill(.white.opacity(isHovering ? 0.12 : 0)))
                .overlay(alignment: .bottom) {
                    Circle().fill(.white).frame(width: 3, height: 3).offset(y: 2).opacity(isOn ? 1 : 0)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle())
        .animation(.easeOut(duration: 0.15), value: isOn)
        .onHover { isHovering = $0 }
        .accessibilityLabel(label)
        .help(label)
    }
}

/// Artwork with the panel's corner curve, or a placeholder when there is none.
struct ArtworkView: View {
    let image: NSImage?
    let size: CGFloat
    let radius: CGFloat

    var body: some View {
        let shape = PanelInsetShape(radius: radius)
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: size, height: size)
                    .clipShape(shape)
            } else {
                // Not clipped: the shape is already its own background, and
                // clipping it here trims the edges of the note symbol.
                ZStack {
                    shape.fill(.white.opacity(0.08))
                    Image(systemName: "music.note")
                        .font(.system(size: size * 0.345, weight: .medium))
                        .foregroundStyle(.faint)
                }
            }
        }
        .frame(width: size, height: size)
    }
}

/// Progress bar you can drag to seek, with elapsed and total time.
/// Redraws once a second, and only while the panel is open.
struct ProgressScrubber: View {
    @ObservedObject var service: NowPlayingService

    @ViewState private var dragFraction: Double?
    @ViewState private var isHovering = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let duration = service.duration
            let elapsed = dragFraction.map { $0 * duration } ?? service.elapsed(at: context.date)
            let fraction = duration > 0 ? elapsed / duration : 0
            let active = isHovering || dragFraction != nil

            VStack(spacing: 5) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.22))
                        Capsule()
                            .fill(.white)
                            .frame(width: max(geo.size.width * fraction, active ? 6 : 0))
                    }
                    .frame(height: active ? 6 : 4)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                dragFraction = min(max(value.location.x / geo.size.width, 0), 1)
                            }
                            .onEnded { _ in
                                if let f = dragFraction { service.seek(to: f * duration) }
                                dragFraction = nil
                            }
                    )
                }
                .frame(height: 10)
                .animation(.easeOut(duration: 0.15), value: active)

                HStack {
                    Text(Self.format(elapsed))
                    Spacer()
                    Text(Self.format(duration))
                }
                .font(.system(size: 12, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(.ink(0.85))
            }
            .onHover { isHovering = $0 }
            .allowsHitTesting(duration > 0)
            .opacity(duration > 0 ? 1 : 0.4)
        }
    }

    static func format(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds > 0 else { return "0:00" }
        let s = Int(seconds)
        return s >= 3600
            ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
            : String(format: "%d:%02d", s / 60, s % 60)
    }
}

struct MediaButton: View {
    let symbol: String
    let size: CGFloat
    let label: String
    let action: () -> Void

    @ViewState private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .foregroundStyle(.primary)
                .frame(width: size + 14, height: size + 10)
                .background(Circle().fill(.white.opacity(isHovering ? 0.12 : 0)))
                .contentShape(Circle())
        }
        .buttonStyle(PressScaleStyle())
        .onHover { isHovering = $0 }
        .accessibilityLabel(label)
    }
}

struct PressScaleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.86 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

// MARK: - Waveform (animated by Core Animation, not the app)

/// Four bouncing bars. The animation runs in the system render server,
/// so the app itself uses essentially no CPU while it plays.
struct WaveformView: NSViewRepresentable {
    var isAnimating: Bool
    var color: NSColor

    func makeNSView(context: Context) -> WaveformBarsView { WaveformBarsView() }

    func updateNSView(_ view: WaveformBarsView, context: Context) {
        view.update(color: color, animating: isAnimating)
    }
}

final class WaveformBarsView: NSView {
    private var bars: [CALayer] = []
    private var animating = false
    private let durations: [CFTimeInterval] = [0.46, 0.58, 0.40, 0.52]

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        for _ in durations {
            let bar = CALayer()
            bar.cornerRadius = 1.25
            bar.anchorPoint = CGPoint(x: 0.5, y: 0.5)
            bar.transform = CATransform3DMakeScale(1, 0.3, 1) // At rest.
            layer?.addSublayer(bar)
            bars.append(bar)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let width: CGFloat = 2.5
        let gap = (bounds.width - width * CGFloat(bars.count)) / CGFloat(max(bars.count - 1, 1))
        for (i, bar) in bars.enumerated() {
            bar.bounds = CGRect(x: 0, y: 0, width: width, height: bounds.height)
            bar.position = CGPoint(x: CGFloat(i) * (width + gap) + width / 2, y: bounds.midY)
        }
        CATransaction.commit()
    }

    func update(color: NSColor, animating: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        bars.forEach { $0.backgroundColor = color.cgColor }
        CATransaction.commit()

        let animating = animating && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        guard animating != self.animating else { return }
        self.animating = animating
        for (i, bar) in bars.enumerated() {
            if animating {
                let pulse = CABasicAnimation(keyPath: "transform.scale.y")
                pulse.fromValue = 0.3
                pulse.toValue = 1
                pulse.duration = durations[i]
                pulse.autoreverses = true
                pulse.repeatCount = .infinity
                pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                // Smooth enough for tiny bars, and far less redrawing than 120 fps.
                pulse.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 24)
                pulse.beginTime = CACurrentMediaTime() - Double(i) * 0.17
                bar.add(pulse, forKey: "pulse")
            } else {
                bar.removeAnimation(forKey: "pulse")
                bar.transform = CATransform3DMakeScale(1, 0.3, 1)
            }
        }
    }
}
