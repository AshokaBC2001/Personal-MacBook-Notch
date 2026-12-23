import SwiftUI

/// Files parked on the notch, as a horizontal row of cards.
struct ShelfPanel: View {
    @ObservedObject var store: ShelfStore
    let isDropTargeted: Bool
    /// Called when a file starts being dragged out of the shelf.
    let onDragOut: () -> Void

    var body: some View {
        if store.items.isEmpty {
            dropZone
        } else {
            ScrollView(.horizontal) {
                LazyHStack(spacing: 8) {
                    ForEach(store.items) { item in
                        ShelfCard(item: item, store: store, onDragOut: onDragOut)
                            .transition(.opacity.combined(with: .scale(scale: 0.9)))
                    }
                    if isDropTargeted {
                        addCard.transition(.opacity)
                    }
                }
                .animation(.smooth(duration: 0.25), value: store.items.map(\.id))
                .animation(.smooth(duration: 0.2), value: isDropTargeted)
            }
            .scrollIndicators(.never)
            .fadesOverflow(.horizontal)
            .onAppear { store.refreshLocations() }
        }
    }

    private var dropZone: some View {
        let shape = PanelInsetShape()
        return VStack(spacing: 6) {
            Image(systemName: isDropTargeted ? "tray.and.arrow.down.fill" : "tray.and.arrow.down")
                .font(.system(size: 22, weight: .light))
                .foregroundStyle(isDropTargeted ? .bright : .faint)
                .contentTransition(.symbolEffect(.replace))
            Text(isDropTargeted ? "Release to add" : "Drop files here")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(isDropTargeted ? .bright : .dim)
            Text("New screenshots show up here too. Drag anything out when you need it.")
                .font(.system(size: 11))
                .foregroundStyle(.faint)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(shape.fill(.white.opacity(isDropTargeted ? 0.08 : 0.03)))
        .overlay(
            shape.strokeBorder(
                .white.opacity(isDropTargeted ? 0.5 : 0.16),
                style: StrokeStyle(lineWidth: 1.2, dash: [5, 4])
            )
        )
        .padding(.bottom, -4) // The same 14 pt gap below as at the sides.
        .animation(.easeOut(duration: 0.15), value: isDropTargeted)
    }

    private var addCard: some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(.white.opacity(0.5), style: StrokeStyle(lineWidth: 1.2, dash: [5, 4]))
            .overlay(Image(systemName: "plus").font(.system(size: 16, weight: .medium)).foregroundStyle(.dim))
            .frame(width: 92)
            .frame(maxHeight: .infinity)
    }
}

struct ShelfCard: View {
    let item: ShelfItem
    @ObservedObject var store: ShelfStore
    let onDragOut: () -> Void

    @ViewState private var isHovering = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)

        VStack(spacing: 6) {
            Image(nsImage: store.icon(for: item.url))
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 48, height: 48)
                .shadow(color: .black.opacity(0.3), radius: 3, y: 1)
            Text(item.name)
                .font(.system(size: 11))
                .foregroundStyle(.primary)
                .lineLimit(2)
                .truncationMode(.middle)
                .multilineTextAlignment(.center)
        }
        .padding(8)
        .frame(width: 92)
        .frame(maxHeight: .infinity)
        .background(shape.fill(.white.opacity(isHovering ? 0.1 : 0.05)))
        .overlay(alignment: .topTrailing) {
            if isHovering {
                IconButton(symbol: "xmark", label: "Remove from Shelf", size: 20) { store.remove(item) }
                    .padding(3)
                    .transition(.opacity)
            }
        }
        .contentShape(shape)
        .onAppear { store.loadThumbnail(for: item.url) }
        .onChange(of: item.url) { _, url in store.loadThumbnail(for: url) }
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.15)) { isHovering = hovering }
        }
        .onTapGesture(count: 2) { store.open(item) }
        .onDrag {
            onDragOut()
            return NSItemProvider(contentsOf: item.url) ?? NSItemProvider(object: item.url as NSURL)
        }
        .contextMenu {
            Button("Open") { store.open(item) }
            Button("Show in Finder") { store.reveal(item) }
            Button("Copy Path") { store.copyPath(item) }
            Button("AirDrop") { store.airDrop([item]) }
            Divider()
            Button("Remove from Shelf") { store.remove(item) }
        }
        .help("\(item.url.path)\nDouble-click to open · drag into any app or folder")
    }
}
