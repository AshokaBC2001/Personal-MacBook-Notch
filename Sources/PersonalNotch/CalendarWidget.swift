import SwiftUI

struct CalendarWidget: View {
    @ObservedObject var service: CalendarService

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(service.selectedDay.formatted(.dateTime.month(.abbreviated)))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                Spacer()
                IconButton(symbol: "plus", label: "New Event in Calendar", size: 20) {
                    service.openCalendarApp()
                }
            }
            .padding(.top, 4)

            switch service.access {
            case .granted:
                eventList
                dayStrip
            case .notAsked:
                permissionPrompt(message: "See your events here", button: "Allow Access")
            case .denied:
                permissionPrompt(message: "Calendar access is off", button: "Open Settings")
            }
        }
        .onAppear { service.refreshAccess() }
    }

    // MARK: - Events

    private var eventList: some View {
        Group {
            if service.events.isEmpty {
                Text("No events")
                    .font(.system(size: 12))
                    .foregroundStyle(.dim)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                // Re-evaluated every 30 s (only while open) for Join / past styling.
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    ScrollViewReader { proxy in
                        ScrollView(.vertical) {
                            VStack(alignment: .leading, spacing: 4) {
                                ForEach(service.events) { event in
                                    EventRow(event: event, now: context.date, service: service)
                                }
                            }
                        }
                        .scrollIndicators(.never)
                        .fadesOverflow(.vertical)
                        .onAppear { showNextEvent(proxy) }
                        .onChange(of: service.events) { showNextEvent(proxy) }
                    }
                }
                .frame(maxHeight: .infinity, alignment: .top)
            }
        }
    }

    /// Skips past the day's finished events to the current or next one.
    private func showNextEvent(_ proxy: ScrollViewProxy) {
        let timed = service.events.filter { !$0.isAllDay }
        guard let next = timed.first(where: { $0.end > .now }), next != timed.first else { return }
        DispatchQueue.main.async { proxy.scrollTo(next.id, anchor: .top) }
    }

    // MARK: - Day strip

    private var dayStrip: some View {
        HStack(spacing: 4) {
            ForEach(service.days, id: \.self) { day in
                DayButton(
                    day: day,
                    isSelected: day == service.selectedDay,
                    isToday: day == service.today
                ) {
                    withAnimation(.snappy(duration: 0.2)) { service.select(day) }
                }
            }
        }
    }

    private func permissionPrompt(message: String, button: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: "calendar")
                .font(.system(size: 20, weight: .light))
                .foregroundStyle(.faint)
            Text(message)
                .font(.system(size: 11))
                .foregroundStyle(.dim)
            HeaderButton(title: button) { service.requestAccess() }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct EventRow: View {
    let event: CalendarEvent
    let now: Date
    @ObservedObject var service: CalendarService

    @ViewState private var isHovering = false

    private var isPast: Bool { event.end <= now }
    private var canJoin: Bool {
        event.meetingURL != nil && now >= event.start.addingTimeInterval(-10 * 60) && now < event.end
    }

    var body: some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 1)
                .fill(event.color)
                .frame(width: 2)

            VStack(alignment: .leading, spacing: 1) {
                Text(event.title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(timeText)
                    .font(.system(size: 11))
                    .foregroundStyle(.ink(0.6))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if canJoin {
                // Drawn by hand: the system's prominent button turns grey in a
                // window that never becomes active, like this panel.
                Button { service.join(event) } label: {
                    Text("Join")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color(red: 0.13, green: 0.6, blue: 0.27)))
                        .contentShape(Capsule())
                }
                .buttonStyle(PressScaleStyle())
            }
        }
        .padding(.vertical, 1)
        .padding(.trailing, 4)
        .fixedSize(horizontal: false, vertical: true)
        .opacity(isPast ? 0.45 : 1)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(.white.opacity(isHovering ? 0.07 : 0))
                .padding(.horizontal, -4)
        )
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .onTapGesture { service.open(event) }
        .help("Open in Calendar")
    }

    private var timeText: String {
        if event.isAllDay { return "All day" }
        let start = event.start.formatted(date: .omitted, time: .shortened)
        let end = event.end.formatted(date: .omitted, time: .shortened)
        return "\(start) – \(end)"
    }
}

struct DayButton: View {
    let day: Date
    let isSelected: Bool
    let isToday: Bool
    let action: () -> Void

    @ViewState private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(day.formatted(.dateTime.weekday(.abbreviated)))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.ink(isSelected ? 0.85 : 0.45))
                Text(day.formatted(.dateTime.day()))
                    .font(.system(size: 12, weight: isToday ? .bold : .semibold))
                    .foregroundStyle(.ink(isSelected ? 1 : 0.5))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(.white.opacity(isSelected ? 0.1 : (isHovering ? 0.05 : 0)))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
    }
}
