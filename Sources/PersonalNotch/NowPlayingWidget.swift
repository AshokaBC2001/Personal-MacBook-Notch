import AppKit
import SwiftUI

struct NowPlayingWidget: View {
    @ObservedObject var service: NowPlayingService

    var body: some View {
        HStack(spacing: 14) {
            artwork

            VStack(alignment: .leading, spacing: 0) {
                Text(service.hasTrack ? service.title : "Not Playing")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.system(size: 14))
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
                    .padding(.top, 3)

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
        guard service.hasTrack else { return "Play something in Music, Spotify or a browser" }
        return service.artist.isEmpty ? service.album : service.artist
    }

    private var artwork: some View {
        ZStack(alignment: .bottomTrailing) {
            ArtworkView(image: service.artwork, size: 120, radius: 20)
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
        .contentShape(Rectangle())
        .onTapGesture { service.openSourceApp() }
        .help(service.sourceIcon == nil ? "" : "Open player")
    }

    private var controls: some View {
        HStack(spacing: 0) {
            MediaButton(symbol: "backward.fill", size: 17, label: "Previous") { service.previous() }
            Spacer(minLength: 0)
            MediaButton(symbol: service.isPlaying ? "pause.fill" : "play.fill", size: 26,
                        label: service.isPlaying ? "Pause" : "Play") { service.togglePlayPause() }
            Spacer(minLength: 0)
            MediaButton(symbol: "forward.fill", size: 17, label: "Next") { service.next() }
        }
        .disabled(!service.hasTrack)
        .opacity(service.hasTrack ? 1 : 0.4)
    }
}

/// Rounded artwork with a placeholder when none is available.
struct ArtworkView: View {
    let image: NSImage?
    let size: CGFloat
    let radius: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    shape.fill(.white.opacity(0.08))
                    Image(systemName: "music.note")
                        .font(.system(size: size * 0.36, weight: .medium))
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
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
                .foregroundStyle(.white.opacity(0.85))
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
                pulse.beginTime = CACurrentMediaTime() - Double(i) * 0.17
                bar.add(pulse, forKey: "pulse")
            } else {
                bar.removeAnimation(forKey: "pulse")
                bar.transform = CATransform3DMakeScale(1, 0.3, 1)
            }
        }
    }
}
