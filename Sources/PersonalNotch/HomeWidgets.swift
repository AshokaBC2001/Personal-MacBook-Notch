import SwiftUI

// MARK: - App launcher

struct LauncherWidget: View {
    @ObservedObject var store: LauncherStore
    /// Called after an app is opened, so the panel can close.
    let onLaunch: () -> Void

    private let columns = [GridItem(.fixed(38), spacing: 10), GridItem(.fixed(38), spacing: 10)]

    var body: some View {
        ScrollView(.vertical) {
            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(store.apps) { app in
                    LauncherIcon(app: app, store: store, onLaunch: onLaunch)
                }
                AddTile { store.chooseApps() }
            }
            .padding(.top, 2)
        }
        .scrollIndicators(.never)
        .fadesOverflow(.vertical)
    }
}

struct LauncherIcon: View {
    let app: LauncherApp
    @ObservedObject var store: LauncherStore
    let onLaunch: () -> Void

    @ViewState private var isHovering = false

    var body: some View {
        Button {
            store.open(app)
            onLaunch()
        } label: {
            Image(nsImage: store.icon(for: app))
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 38, height: 38)
                .scaleEffect(isHovering ? 1.08 : 1)
                .shadow(color: .black.opacity(0.3), radius: 3, y: 1)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle())
        .onHover { hovering in
            withAnimation(.spring(response: 0.25, dampingFraction: 0.7)) { isHovering = hovering }
        }
        .contextMenu {
            Button("Open") { store.open(app); onLaunch() }
            Divider()
            Button("Move Left") { store.move(app, by: -1) }
            Button("Move Right") { store.move(app, by: 1) }
            Divider()
            Button("Remove from Launcher") { store.remove(app) }
        }
        .help(app.name)
        .accessibilityLabel("Open \(app.name)")
    }
}

struct AddTile: View {
    let action: () -> Void
    @ViewState private var isHovering = false

    var body: some View {
        Button(action: action) {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(.white.opacity(isHovering ? 0.14 : 0.08))
                .frame(width: 38, height: 38)
                .overlay(
                    Image(systemName: "plus")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.ink(0.8))
                )
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help("Add an app")
        .accessibilityLabel("Add an app")
    }
}

// MARK: - Quick notes

struct NotesWidget: View {
    @ObservedObject var store: NotesStore
    @ObservedObject var viewModel: NotchViewModel

    @FocusState private var fieldFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            input
                .padding(.top, 4)

            if store.notes.isEmpty {
                Text("Jot down anything - it stays here until you delete it.")
                    .font(.system(size: 11))
                    .foregroundStyle(.ink(0.45))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    ScrollView(.vertical) {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(store.displayNotes) { note in
                                NoteRow(note: note, now: context.date, store: store)
                            }
                        }
                        .animation(.smooth(duration: 0.25), value: store.displayNotes.map(\.id))
                    }
                    .scrollIndicators(.never)
                    .fadesOverflow(.vertical)
                }
            }
        }
        .onChange(of: fieldFocused) { _, focused in
            if !focused, viewModel.isTyping { viewModel.endTyping() }
        }
        .onChange(of: viewModel.isTyping) { _, typing in
            if !typing { fieldFocused = false }
        }
    }

    /// Looks like a heading until clicked; then it accepts typing.
    @ViewBuilder
    private var input: some View {
        if viewModel.isTyping {
            TextField("What's on your mind?", text: $store.draft)
                .textFieldStyle(.plain)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .focused($fieldFocused)
                .onSubmit {
                    store.add(store.draft)
                    store.draft = ""
                    fieldFocused = true // Ready for the next note.
                }
                .onExitCommand { viewModel.endTyping() }
                .onAppear {
                    DispatchQueue.main.async { fieldFocused = true }
                }
        } else {
            Button {
                viewModel.beginTyping()
            } label: {
                HStack(spacing: 6) {
                    Text(store.draft.isEmpty ? "What's on your mind?" : store.draft)
                        .font(.system(size: 14, weight: .semibold))
                        .lineLimit(1)
                        .foregroundStyle(.ink(0.85))
                    Spacer(minLength: 0)
                    Image(systemName: "square.and.pencil")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.ink(0.4))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Add a note")
        }
    }
}

struct NoteRow: View {
    let note: QuickNote
    let now: Date
    @ObservedObject var store: NotesStore

    @ViewState private var isHovering = false

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                Text(note.text)
                    .font(.system(size: 13))
                    .foregroundStyle(.ink(note.isDone ? 0.45 : 1))
                    .strikethrough(note.isDone, color: .white.opacity(0.45))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Text(Self.age(now.timeIntervalSince(note.createdAt)))
                    .font(.system(size: 10))
                    .foregroundStyle(.ink(0.45))
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if isHovering {
                IconButton(symbol: "xmark", label: "Delete Note", size: 20) { store.delete(note) }
                    .transition(.opacity)
            }

            Button {
                withAnimation(.snappy(duration: 0.2)) { store.toggleDone(note) }
            } label: {
                Image(systemName: note.isDone ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 15, weight: .regular))
                    .foregroundStyle(.ink(note.isDone ? 0.9 : 0.6))
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 20, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(note.isDone ? "Mark as not done" : "Mark as done")
        }
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.15)) { isHovering = hovering }
        }
        .help(note.text)
        .contextMenu {
            Button("Copy") { store.copy(note) }
            Button(note.isDone ? "Mark as Not Done" : "Mark as Done") { store.toggleDone(note) }
            Button("Delete") { store.delete(note) }
            if store.hasDone {
                Divider()
                Button("Clear Finished Notes") { store.clearDone() }
            }
        }
    }

    static func age(_ seconds: TimeInterval) -> String {
        switch seconds {
        case ..<60: "Just now"
        case ..<3600: "\(Int(seconds / 60)) min ago"
        case ..<86_400: "\(Int(seconds / 3600)) hr ago"
        case ..<604_800: "\(Int(seconds / 86_400)) day\(seconds < 172_800 ? "" : "s") ago"
        default: "\(Int(seconds / 604_800)) wk ago"
        }
    }
}
