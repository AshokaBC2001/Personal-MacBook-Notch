import SwiftUI

struct CalendarWidget: View {
    @ObservedObject var service: CalendarService

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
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
    }

    // MARK: - Events

    private var eventList: some View {
        Group {
            if service.events.isEmpty {
                Text("No events")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                // Re-evaluated every 30 s (only while open) for Join / past styling.
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    ScrollView(.vertical) {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(service.events) { event in
                                EventRow(event: event, now: context.date, service: service)
                            }
                        }
                    }
                    .scrollIndicators(.never)
                }
                .frame(maxHeight: .infinity, alignment: .top)
            }
        }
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
                .foregroundStyle(.tertiary)
            Text(message)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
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

            VStack(alignment: .leading, spacing: 2) {
                Text(event.title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(timeText)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if canJoin {
                Button("Join") { service.join(event) }
                    .buttonStyle(.glassProminent)
                    .controlSize(.small)
                    .tint(.green)
            }
        }
        .padding(.vertical, 3)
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
            VStack(spacing: 2) {
                Text(day.formatted(.dateTime.weekday(.abbreviated)))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(isSelected ? 0.85 : 0.45))
                Text(day.formatted(.dateTime.day()))
                    .font(.system(size: 14, weight: isToday ? .bold : .semibold))
                    .foregroundStyle(.white.opacity(isSelected ? 1 : 0.5))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(.white.opacity(isSelected ? 0.1 : (isHovering ? 0.05 : 0)))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
    }
}
