import SwiftUI

/// The notch silhouette: flat top that flares outward into the menu bar,
/// straight sides, and rounded bottom corners. All corners use continuous
/// ("squircle") curves like Apple's: the bend eases in gradually instead of
/// starting abruptly, so corners look softer than a plain arc.
struct NotchShape: Shape {
    var topRadius: CGFloat
    var bottomRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topRadius, bottomRadius) }
        set {
            topRadius = newValue.first
            bottomRadius = newValue.second
        }
    }

    static let closedRadii: (top: CGFloat, bottom: CGFloat) = (6, 11)
    static let openRadii: (top: CGFloat, bottom: CGFloat) = (24, 44)

    /// How far a continuous corner reaches along each edge, relative to its radius.
    static let smoothing: CGFloat = 1.3
    /// Where the curve's handles sit, as a fraction of that reach (from the corner).
    static let handle: CGFloat = 0.33

    func path(in rect: CGRect) -> Path {
        let t = min(topRadius, rect.width / 4, rect.height / 2)
        // Bottom corner reach, kept inside the available side and bottom edges.
        let k = max(min(bottomRadius * Self.smoothing, rect.height - t, (rect.width - 2 * t) / 2), 0)
        let h = Self.handle

        let left = rect.minX + t
        let right = rect.maxX - t
        let bottom = rect.maxY

        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))

        // Top-left flare into the menu bar.
        p.addCurve(to: CGPoint(x: left, y: rect.minY + t),
                   control1: CGPoint(x: rect.minX + t * 0.62, y: rect.minY),
                   control2: CGPoint(x: left, y: rect.minY + t * 0.38))

        // Left side, then bottom-left corner.
        p.addLine(to: CGPoint(x: left, y: bottom - k))
        p.addCurve(to: CGPoint(x: left + k, y: bottom),
                   control1: CGPoint(x: left, y: bottom - k * h),
                   control2: CGPoint(x: left + k * h, y: bottom))

        // Bottom edge, then bottom-right corner.
        p.addLine(to: CGPoint(x: right - k, y: bottom))
        p.addCurve(to: CGPoint(x: right, y: bottom - k),
                   control1: CGPoint(x: right - k * h, y: bottom),
                   control2: CGPoint(x: right, y: bottom - k * h))

        // Right side, then top-right flare.
        p.addLine(to: CGPoint(x: right, y: rect.minY + t))
        p.addCurve(to: CGPoint(x: rect.maxX, y: rect.minY),
                   control1: CGPoint(x: right, y: rect.minY + t * 0.38),
                   control2: CGPoint(x: rect.maxX - t * 0.62, y: rect.minY))

        p.closeSubpath()
        return p
    }
}

/// A rounded rectangle with the panel's own corner curve, so an outline placed
/// inside the panel runs parallel to the panel's edge.
struct PanelInsetShape: InsettableShape {
    /// The open panel's 44 pt corners, seen from 14 pt inside.
    var radius: CGFloat = 32
    var inset: CGFloat = 0

    func inset(by amount: CGFloat) -> PanelInsetShape {
        PanelInsetShape(radius: radius, inset: inset + amount)
    }

    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: inset, dy: inset)
        let k = max(min((radius - inset) * NotchShape.smoothing, r.width / 2, r.height / 2), 0)
        let h = k * NotchShape.handle

        var p = Path()
        p.move(to: CGPoint(x: r.minX + k, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - k, y: r.minY))
        p.addCurve(to: CGPoint(x: r.maxX, y: r.minY + k),
                   control1: CGPoint(x: r.maxX - h, y: r.minY), control2: CGPoint(x: r.maxX, y: r.minY + h))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - k))
        p.addCurve(to: CGPoint(x: r.maxX - k, y: r.maxY),
                   control1: CGPoint(x: r.maxX, y: r.maxY - h), control2: CGPoint(x: r.maxX - h, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + k, y: r.maxY))
        p.addCurve(to: CGPoint(x: r.minX, y: r.maxY - k),
                   control1: CGPoint(x: r.minX + h, y: r.maxY), control2: CGPoint(x: r.minX, y: r.maxY - h))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + k))
        p.addCurve(to: CGPoint(x: r.minX + k, y: r.minY),
                   control1: CGPoint(x: r.minX, y: r.minY + h), control2: CGPoint(x: r.minX + h, y: r.minY))
        p.closeSubpath()
        return p
    }
}

struct NotchView: View {
    @ObservedObject var viewModel: NotchViewModel
    @ObservedObject var clipboard: ClipboardStore
    @ObservedObject var nowPlaying: NowPlayingService
    let shelf: ShelfStore
    let calendar: CalendarService
    let notes: NotesStore
    let launcher: LauncherStore
    @ObservedObject var keepAwake: KeepAwake

    private var expanded: Bool { viewModel.isExpanded }
    private var isGlass: Bool { viewModel.theme == .glass }
    private var topRadius: CGFloat { (expanded ? NotchShape.openRadii : NotchShape.closedRadii).top }
    private var bottomRadius: CGFloat { (expanded ? NotchShape.openRadii : NotchShape.closedRadii).bottom }

    private var size: CGSize {
        if expanded {
            return CGSize(width: viewModel.expandedWidth, height: viewModel.expandedHeight)
        }
        return closedSize
    }

    private var closedSize: CGSize {
        let topRadius = NotchShape.closedRadii.top
        let wings = viewModel.showsLiveActivity && !expanded ? NotchViewModel.activitySideWidth * 2 : 0
        return CGSize(width: viewModel.notchSize.width + wings + topRadius * 2, height: viewModel.notchSize.height)
    }

    var body: some View {
        let shape = NotchShape(topRadius: topRadius, bottomRadius: bottomRadius)

        ZStack(alignment: .top) {
            background(shape)

            ZStack(alignment: .top) {
                if expanded {
                    ExpandedContent(viewModel: viewModel, clipboard: clipboard, nowPlaying: nowPlaying, shelf: shelf,
                                    calendar: calendar, notes: notes, launcher: launcher, keepAwake: keepAwake)
                        .padding(.horizontal, topRadius)
                        // Lifts text off bright backdrops.
                        .shadow(color: .black.opacity(isGlass ? 0.3 : 0), radius: isGlass ? 2.5 : 0, y: isGlass ? 0.5 : 0)
                        .transition(
                            .asymmetric(
                                insertion: .opacity
                                    .combined(with: .scale(scale: 0.96, anchor: .top))
                                    .animation(.smooth(duration: 0.3).delay(0.06)),
                                removal: .opacity.animation(.easeOut(duration: 0.12))
                            )
                        )
                }
            }
            .frame(width: size.width, height: size.height, alignment: .top)
            // The glass keeps its open corners while it moves, so its content does too.
            .clipShape(isGlass ? NotchShape(topRadius: NotchShape.openRadii.top,
                                            bottomRadius: NotchShape.openRadii.bottom) : shape)

            ZStack(alignment: .top) {
                if !expanded && viewModel.showsLiveActivity {
                    LiveActivityView(nowPlaying: nowPlaying, notchSize: viewModel.notchSize,
                                     showsMusic: viewModel.musicActive, keepAwake: keepAwake.isOn)
                        .environment(\.theme, .black) // Always on the black notch.
                        .padding(.horizontal, topRadius)
                        .transition(.opacity.animation(.easeInOut(duration: 0.2)))
                }
            }
            .frame(width: size.width, height: size.height, alignment: .top)
            .clipShape(shape)
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        // Glass brings its own shadow.
        .shadow(color: .black.opacity(expanded && !isGlass ? 0.4 : 0), radius: expanded && !isGlass ? 20 : 0,
                y: expanded && !isGlass ? 8 : 0)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .dark)
        .environment(\.theme, viewModel.theme)
    }

    /// Black: one solid shape, so the panel reads as one piece with the notch.
    /// Glass: the notch itself stays black, and glass grows out from behind it.
    @ViewBuilder
    private func background(_ shape: NotchShape) -> some View {
        if isGlass {
            ZStack(alignment: .top) {
                if expanded {
                    GlassPanel()
                        .transition(GrowFromNotch(notch: closedSize, panel: size))
                }
                NotchShape(topRadius: NotchShape.closedRadii.top, bottomRadius: NotchShape.closedRadii.bottom)
                    .fill(.black)
                    .frame(width: closedSize.width, height: closedSize.height)
            }
        } else {
            shape.fill(.black)
                .frame(width: size.width, height: size.height)
        }
    }
}

// MARK: - Expanded panel

struct ExpandedContent: View {
    @ObservedObject var viewModel: NotchViewModel
    @ObservedObject var clipboard: ClipboardStore
    @ObservedObject var nowPlaying: NowPlayingService
    @ObservedObject var shelf: ShelfStore
    let calendar: CalendarService
    let notes: NotesStore
    let launcher: LauncherStore
    let keepAwake: KeepAwake

    var body: some View {
        VStack(spacing: 0) {
            TopBar(viewModel: viewModel, clipboard: clipboard, shelf: shelf, keepAwake: keepAwake)
                .frame(height: viewModel.notchSize.height)

            Group {
                switch viewModel.tab {
                case .home:
                    HStack(spacing: 18) {
                        NowPlayingWidget(service: nowPlaying)
                            .frame(width: 290)
                        SectionDivider()
                        CalendarWidget(service: calendar)
                            .frame(maxWidth: .infinity)
                        SectionDivider()
                        LauncherWidget(store: launcher) { viewModel.collapse() }
                            .frame(width: 86)
                        SectionDivider()
                        NotesWidget(store: notes, viewModel: viewModel)
                            .frame(width: 230)
                    }
                case .shelf:
                    ShelfPanel(store: shelf, isDropTargeted: viewModel.isDropTargeted) {
                        viewModel.dragStarted()
                    }
                case .clipboard:
                    ClipboardPanel(store: clipboard) { viewModel.dragStarted() }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(.horizontal, 14)
            .padding(.top, 6)
            .padding(.bottom, 18)
        }
        // Files dropped anywhere on the open panel go to the shelf.
        .dropDestination(for: URL.self) { urls, _ in
            let files = urls.filter(\.isFileURL)
            shelf.add(files)
            return !files.isEmpty
        } isTargeted: { targeted in
            if targeted && viewModel.tab != .shelf {
                withAnimation(.snappy(duration: 0.25)) { viewModel.tab = .shelf }
            }
            viewModel.isDropTargeted = targeted
            viewModel.dropTargetChanged(targeted)
        }
    }
}

struct TopBar: View {
    @ObservedObject var viewModel: NotchViewModel
    @ObservedObject var clipboard: ClipboardStore
    @ObservedObject var shelf: ShelfStore
    @ObservedObject var keepAwake: KeepAwake

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 6) {
                ForEach(NotchTab.allCases, id: \.self) { tab in
                    TabButton(tab: tab, isSelected: viewModel.tab == tab) {
                        withAnimation(.snappy(duration: 0.25)) { viewModel.tab = tab }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // Keep clear of the camera housing.
            Color.clear.frame(width: viewModel.notchSize.width + 8)

            HStack(spacing: 8) {
                if viewModel.tab == .shelf && !shelf.items.isEmpty {
                    IconButton(symbol: "square.and.arrow.up", label: "AirDrop All", size: 22) { shelf.airDrop(shelf.items) }
                    HeaderButton(title: "Clear") { shelf.clear() }
                }
                if viewModel.tab == .clipboard {
                    if clipboard.isPaused {
                        Text("Paused")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.orange)
                    } else if clipboard.hasUnpinned {
                        HeaderButton(title: "Clear") { clipboard.clearAll() }
                    }
                }
                KeepAwakeButton(keepAwake: keepAwake)
                BarIconButton(symbol: "gearshape", label: "Settings", weight: .regular) { viewModel.showMenu() }
                BarIconButton(symbol: "xmark", label: "Close", weight: .bold) { viewModel.collapse() }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, 6)
    }
}

/// Thin vertical line between Home sections.
struct SectionDivider: View {
    var body: some View {
        Rectangle()
            .fill(.white.opacity(0.14))
            .frame(width: 1)
            .padding(.vertical, 2)
    }
}

/// Plain top-bar tab: bright when selected, dimmed otherwise.
struct TabButton: View {
    let tab: NotchTab
    let isSelected: Bool
    let action: () -> Void

    @ViewState private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: tab.symbol)
                .font(.system(size: tab == .home ? 15 : 13, weight: .semibold))
                .foregroundStyle(.ink(isSelected ? 1 : (isHovering ? 0.8 : 0.45)))
                .frame(width: 28, height: 24)
                .contentShape(Rectangle())
                .animation(.easeOut(duration: 0.15), value: isSelected)
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .accessibilityLabel(tab.title)
        .help(tab.title)
    }
}

/// Gear / close icons in the top bar: bare white glyphs.
struct BarIconButton: View {
    let symbol: String
    let label: String
    var weight: Font.Weight = .regular
    let action: () -> Void

    @ViewState private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: weight))
                .foregroundStyle(.ink(isHovering ? 1 : 0.85))
                .frame(width: 26, height: 26)
                .background(Circle().fill(.white.opacity(isHovering ? 0.12 : 0)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .accessibilityLabel(label)
        .help(label)
    }
}

// MARK: - Closed notch while music plays

struct LiveActivityView: View {
    @ObservedObject var nowPlaying: NowPlayingService
    let notchSize: CGSize
    let showsMusic: Bool
    let keepAwake: Bool

    var body: some View {
        HStack(spacing: 0) {
            Group {
                if showsMusic {
                    ArtworkView(image: nowPlaying.artwork, size: 20, radius: 5)
                }
            }
            .frame(width: NotchViewModel.activitySideWidth, alignment: .center)

            Spacer(minLength: notchSize.width)

            HStack(spacing: 4) {
                if keepAwake {
                    Image(systemName: "cup.and.saucer.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.orange)
                        .help("Keep Awake is on")
                }
                if showsMusic {
                    WaveformView(isAnimating: nowPlaying.isPlaying, color: NSColor(nowPlaying.accentColor))
                        .frame(width: 16, height: 12)
                }
            }
            .frame(width: NotchViewModel.activitySideWidth, alignment: .center)
        }
        .frame(height: notchSize.height)
    }
}

/// Coffee cup in the top bar: glows orange while the Mac is kept awake.
struct KeepAwakeButton: View {
    @ObservedObject var keepAwake: KeepAwake
    @ViewState private var isHovering = false

    var body: some View {
        Button {
            withAnimation(.snappy(duration: 0.2)) { keepAwake.toggle() }
        } label: {
            Image(systemName: keepAwake.isOn ? "cup.and.saucer.fill" : "cup.and.saucer")
                .font(.system(size: 14, weight: .regular))
                .foregroundStyle(keepAwake.isOn ? Color.orange : .white.opacity(isHovering ? 1 : 0.85))
                .shadow(color: .orange.opacity(keepAwake.isOn ? 0.8 : 0), radius: 6)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 26, height: 26)
                .background(Circle().fill(.white.opacity(isHovering ? 0.12 : 0)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help(keepAwake.isOn ? "Keep Awake is on — click to allow sleep" : "Keep Awake: stop the Mac from sleeping")
        .accessibilityLabel(keepAwake.isOn ? "Turn off Keep Awake" : "Turn on Keep Awake")
    }
}
