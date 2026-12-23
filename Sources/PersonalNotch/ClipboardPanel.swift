import SwiftUI

/// Clipboard history as a horizontal row of cards (newest first).
struct ClipboardPanel: View {
    @ObservedObject var store: ClipboardStore
    /// Called when copied text starts being dragged out.
    let onDragOut: () -> Void

    var body: some View {
        if store.items.isEmpty {
            emptyState
        } else {
            ScrollView(.horizontal) {
                LazyHStack(spacing: 8) {
                    ForEach(store.displayItems) { item in
                        ClipboardCard(item: item, store: store, onDragOut: onDragOut)
                            .transition(.opacity.combined(with: .scale(scale: 0.9)))
                    }
                }
                .animation(.smooth(duration: 0.25), value: store.displayItems.map(\.id))
            }
            .scrollIndicators(.never)
            .fadesOverflow(.horizontal)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "clipboard")
                .font(.system(size: 22, weight: .light))
                .foregroundStyle(.faint)
            Text("Nothing copied in the last 30 min")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.dim)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct ClipboardCard: View {
    let item: ClipboardItem
    @ObservedObject var store: ClipboardStore
    let onDragOut: () -> Void

    @ViewState private var isHovering = false
    @ViewState private var didCopy = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)

        VStack(alignment: .leading, spacing: 0) {
            Text(item.preview)
                .font(.system(size: 12))
                .foregroundStyle(.primary)
                .lineLimit(4)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.trailing, isHovering || item.isPinned ? 20 : 0)

            Spacer(minLength: 4)

            HStack(spacing: 6) {
                TimelineView(.periodic(from: .now, by: 15)) { context in
                    meta(now: context.date)
                }
                Spacer(minLength: 0)
                copyButton
            }
        }
        .padding(10)
        .frame(width: 150)
        .frame(maxHeight: .infinity)
        .background(shape.fill(.white.opacity(isHovering ? 0.1 : 0.06)))
        .overlay(alignment: .topTrailing) {
            if isHovering {
                VStack(spacing: 0) {
                    IconButton(symbol: item.isPinned ? "pin.slash" : "pin",
                               label: item.isPinned ? "Unpin" : "Pin", size: 22) { store.togglePin(item) }
                    IconButton(symbol: "xmark", label: "Delete", size: 22) { store.delete(item) }
                }
                .padding(4)
                .transition(.opacity)
            } else if item.isPinned {
                Image(systemName: "pin.fill")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.yellow.opacity(0.9))
                    .rotationEffect(.degrees(45))
                    .padding(10)
            }
        }
        .contentShape(shape)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.15)) { isHovering = hovering }
        }
        .onDrag {
            onDragOut()
            return NSItemProvider(object: item.text as NSString)
        } preview: {
            Text(item.preview)
                .font(.system(size: 12))
                .foregroundStyle(.white)
                .lineLimit(3)
                .padding(10)
                .frame(maxWidth: 200, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(white: 0.15)))
        }
        .help(String(item.text.prefix(1_000)) + "\n\nDrag into any app to insert this text")
    }

    private func meta(now: Date) -> some View {
        let age = max(now.timeIntervalSince(item.copiedAt), 0)
        return VStack(alignment: .leading, spacing: 4) {
            Text(Self.relative(age))
                .font(.system(size: 10))
                .monospacedDigit()
                .foregroundStyle(.dim)
            if !item.isPinned {
                ExpiryBar(fraction: 1 - age / ClipboardStore.lifetime)
            }
        }
    }

    private var copyButton: some View {
        Button {
            store.copy(item)
            withAnimation(.snappy) { didCopy = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.3) {
                withAnimation(.snappy) { didCopy = false }
            }
        } label: {
            Image(systemName: didCopy ? "checkmark" : "doc.on.doc")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(didCopy ? Color.green : Color.primary)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 14, height: 14)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .controlSize(.small)
        .accessibilityLabel(didCopy ? "Copied" : "Copy")
        .help("Copy")
    }

    static func relative(_ age: TimeInterval) -> String {
        switch age {
        case ..<60: "Just now"
        case ..<3600: "\(Int(age / 60))m ago"
        default: "\(Int(age / 3600))h ago"
        }
    }
}

// MARK: - Small shared components

/// Thin bar showing how much of the 30-minute window is left.
struct ExpiryBar: View {
    let fraction: Double

    var body: some View {
        let clamped = min(max(fraction, 0), 1)
        Capsule()
            .fill(.white.opacity(0.12))
            .frame(width: 34, height: 3)
            .overlay(alignment: .leading) {
                Capsule()
                    .fill(clamped < 0.17 ? Color.orange.opacity(0.85) : Color.white.opacity(0.45))
                    .frame(width: 34 * clamped, height: 3)
            }
            .accessibilityLabel("\(Int((clamped * 30).rounded())) minutes left")
    }
}

struct IconButton: View {
    let symbol: String
    let label: String
    var size: CGFloat = 26
    let action: () -> Void

    @ViewState private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.42, weight: .semibold))
                .foregroundStyle(isHovering ? .bright : .dim)
                .frame(width: size, height: size)
                .background(Circle().fill(.white.opacity(isHovering ? 0.14 : 0)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .accessibilityLabel(label)
        .help(label)
    }
}

struct HeaderButton: View {
    let title: String
    let action: () -> Void

    @ViewState private var isHovering = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(isHovering ? .bright : .dim)
                .padding(.horizontal, 9)
                .padding(.vertical, 3)
                .background(Capsule().fill(.white.opacity(isHovering ? 0.14 : 0.07)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
    }
}

/// Fades the trailing edge of a scroll view while there is more to scroll to.
private struct OverflowFade: ViewModifier {
    let axis: Axis
    @ViewState private var hasMore = false

    func body(content: Content) -> some View {
        let vertical = axis == .vertical
        content
            .onScrollGeometryChange(for: Bool.self) { geometry in
                vertical
                    ? geometry.contentSize.height - geometry.visibleRect.maxY > 4
                    : geometry.contentSize.width - geometry.visibleRect.maxX > 4
            } action: { _, more in
                hasMore = more
            }
            .mask {
                let layout = vertical ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
                layout {
                    Rectangle()
                    LinearGradient(colors: [.black, .black.opacity(hasMore ? 0 : 1)],
                                   startPoint: vertical ? .top : .leading,
                                   endPoint: vertical ? .bottom : .trailing)
                        .frame(width: vertical ? nil : 36, height: vertical ? 10 : nil)
                }
            }
    }
}

extension View {
    func fadesOverflow(_ axis: Axis) -> some View { modifier(OverflowFade(axis: axis)) }
}
