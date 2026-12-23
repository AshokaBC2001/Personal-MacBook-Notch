import AppKit
import EventKit
import SwiftUI

struct CalendarEvent: Identifiable, Equatable {
    let id: String
    let eventID: String
    let title: String
    let start: Date
    let end: Date
    let isAllDay: Bool
    let color: Color
    let meetingURL: URL?
}

/// Events for a selected day (yesterday / today / tomorrow). Change-driven:
/// reloads only when the calendar database changes or the day rolls over.
@MainActor
final class CalendarService: ObservableObject {
    enum Access { case notAsked, granted, denied }

    @Published private(set) var access: Access
    @Published private(set) var today = Calendar.current.startOfDay(for: .now)
    @Published private(set) var selectedDay = Calendar.current.startOfDay(for: .now)
    @Published private(set) var events: [CalendarEvent] = []

    /// Created only once access is granted (or being requested), so the app
    /// doesn't load the calendar database for nothing.
    private var store: EKEventStore?
    private var storeObserver: NSObjectProtocol?

    private func makeStore() -> EKEventStore {
        if let store { return store }
        let created = EKEventStore()
        store = created
        storeObserver = NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged, object: created, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.scheduleReload() }
        }
        return created
    }
    private var reloadWork: DispatchWorkItem?

    var days: [Date] {
        (-1...1).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: today) }
    }

    init() {
        access = Self.currentAccess()
    }

    func start() {
        NotificationCenter.default.addObserver(
            forName: .NSCalendarDayChanged, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.dayChanged() }
        }
        reload()
    }

    // MARK: - Access

    private static func currentAccess() -> Access {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: .granted
        case .notDetermined: .notAsked
        default: .denied
        }
    }

    func requestAccess() {
        if access == .denied {
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
                NSWorkspace.shared.open(url)
            }
            return
        }
        NSApp.activate()
        makeStore().requestFullAccessToEvents { [weak self] _, _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.access = Self.currentAccess()
                    self.reload()
                }
            }
        }
    }

    /// Notices access granted or removed in System Settings since last time.
    func refreshAccess() {
        if access != Self.currentAccess() { reload() }
    }

    // MARK: - Loading

    func select(_ day: Date) {
        selectedDay = Calendar.current.startOfDay(for: day)
        reload()
    }

    private func dayChanged() {
        today = Calendar.current.startOfDay(for: .now)
        selectedDay = today
        reload()
    }

    /// Calendar syncs can fire many change notifications in a row.
    private func scheduleReload() {
        reloadWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.reload() }
        }
        reloadWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    private func reload() {
        let current = Self.currentAccess()
        if access != current { access = current }
        guard access == .granted,
              let end = Calendar.current.date(byAdding: .day, value: 1, to: selectedDay)
        else {
            if !events.isEmpty { events = [] }
            return
        }
        let store = makeStore()
        let predicate = store.predicateForEvents(withStart: selectedDay, end: end, calendars: nil)
        let loaded = store.events(matching: predicate)
            .filter { $0.status != .canceled }
            .sorted { a, b in
                if a.isAllDay != b.isAllDay { return a.isAllDay }
                return a.startDate < b.startDate
            }
            .map { event in
                CalendarEvent(
                    id: "\(event.eventIdentifier ?? UUID().uuidString)-\(event.startDate.timeIntervalSince1970)",
                    eventID: event.eventIdentifier ?? "",
                    title: event.title?.isEmpty == false ? event.title! : "Untitled",
                    start: event.startDate,
                    end: event.endDate,
                    isAllDay: event.isAllDay,
                    color: Color(nsColor: event.calendar?.color ?? .systemBlue),
                    meetingURL: Self.meetingURL(in: event)
                )
            }
        if loaded != events { events = loaded }
    }

    // MARK: - Actions

    func open(_ event: CalendarEvent) {
        if let url = URL(string: "ical://ekevent/\(event.eventID)?method=show&options=more"),
           NSWorkspace.shared.open(url) {
            return
        }
        openCalendarApp()
    }

    func openCalendarApp() {
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Calendar.app"))
    }

    func join(_ event: CalendarEvent) {
        if let url = event.meetingURL { NSWorkspace.shared.open(url) }
    }

    // MARK: - Meeting links

    private static let meetingPattern = try! NSRegularExpression(
        pattern: #"https://([\w-]+\.)*(zoom\.us/(j|my|w)/|meet\.google\.com/|teams\.microsoft\.com/(l/meetup-join|meet)/|teams\.live\.com/meet/|webex\.com/)[^\s<>"')]*"#,
        options: .caseInsensitive
    )

    private static func meetingURL(in event: EKEvent) -> URL? {
        let sources = [event.url?.absoluteString, event.location, event.notes].compactMap { $0 }
        for text in sources {
            let range = NSRange(text.startIndex..., in: text)
            if let match = meetingPattern.firstMatch(in: text, range: range),
               let swiftRange = Range(match.range, in: text),
               let url = URL(string: String(text[swiftRange])) {
                return url
            }
        }
        return nil
    }
}
