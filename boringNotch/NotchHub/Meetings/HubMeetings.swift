//
//  HubMeetings.swift
//  boringNotch
//
//  NotchHub: next meeting, video links, Join / Join + Notes (brief 6.4), and the
//  "in a meeting with other people" signal Focus Guard and Meeting mode use (M6).
//  Source: macOS Calendar via EventKit (your Google calendar is added there).
//

import AppKit
import EventKit
import SwiftUI

struct HubMeeting: Identifiable, Hashable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    let isAllDay: Bool
    let calendarColor: Color
    var calendarTitle = ""
    let location: String
    let videoURL: URL?
    let otherAttendees: Int

    var provider: String? {
        guard let host = videoURL?.host?.lowercased() else { return nil }
        if host.contains("meet.google") { return "Google Meet" }
        if host.contains("zoom") { return "Zoom" }
        if host.contains("teams") { return "Teams" }
        if host.contains("webex") { return "Webex" }
        return "Video"
    }

    func minutesUntil(_ now: Date) -> Int {
        Int((start.timeIntervalSince(now) / 60).rounded(.up))
    }

    func isInProgress(_ now: Date) -> Bool { start <= now && now < end }

    // NotchHub: a real meeting has someone else on the invite or a video link.
    // Solo blocks you made for yourself (e.g. "Wind down") are not meetings.
    var isRealMeeting: Bool { otherAttendees > 0 || videoURL != nil }
}

enum HubNotesApp: String, CaseIterable, Identifiable {
    case granola = "Granola"
    case wispr = "Wispr Flow"
    case none = "None"

    var id: String { rawValue }
}

@MainActor
final class HubMeetings: ObservableObject {
    static let shared = HubMeetings()

    static let ignoreTitlesKey = "hub.meetings.ignoreTitles"
    static let notesAppKey = "hub.meetings.notesApp"
    static let defaultIgnoreTitles = "Focus, Hold"

    @Published private(set) var authorized = false
    @Published private(set) var today: [HubMeeting] = []
    @Published private(set) var now = Date()
    /// Events for the month on show (Home calendar pane and Calendar tab), keyed by start of day.
    @Published private(set) var monthEvents: [Date: [HubMeeting]] = [:]
    /// The month the grids show. Shared, so Home and the Calendar tab stay on the same month.
    @Published var displayedMonth = HubMonth.start(of: Date()) {
        didSet { Task { await loadMonth(containing: displayedMonth) } }
    }
    @Published var selectedDay = Calendar.current.startOfDay(for: Date()) {
        didSet {
            if !Calendar.current.isDate(selectedDay, equalTo: displayedMonth, toGranularity: .month) {
                displayedMonth = HubMonth.start(of: selectedDay)
            }
        }
    }

    /// Move the grids by whole months (‹ ›).
    func showMonth(by months: Int) {
        if let moved = Calendar.current.date(byAdding: .month, value: months, to: displayedMonth) {
            displayedMonth = HubMonth.start(of: moved)
            // Keep the Calendar tab's agenda on a day in the month on show: today, else the 1st.
            let today = Date()
            selectedDay = Calendar.current.isDate(today, equalTo: displayedMonth, toGranularity: .month)
                ? Calendar.current.startOfDay(for: today) : displayedMonth
        }
    }

    /// Back to this month, with today selected.
    func showToday() {
        selectedDay = Calendar.current.startOfDay(for: Date())
        displayedMonth = HubMonth.start(of: Date())
    }

    private let store = EKEventStore()
    private var loop: Task<Void, Never>?
    private var observer: NSObjectProtocol?

    var notesApp: HubNotesApp {
        HubNotesApp(rawValue: UserDefaults.standard.string(forKey: Self.notesAppKey) ?? "") ?? .granola
    }

    /// Next meeting today that hasn't ended (in progress counts).
    var next: HubMeeting? {
        today.first { !$0.isAllDay && $0.end > now }
    }

    /// Minutes to the next real meeting, for the closed-notch "Meet in Xm" countdown.
    /// Solo events (no other attendees, no video link) are skipped.
    var minutesToNext: Int? {
        guard let meeting = today.first(where: { !$0.isAllDay && $0.isRealMeeting && $0.start > now }) else { return nil }
        return meeting.minutesUntil(now)
    }

    /// A scheduled meeting in progress with at least one other person (solo blocks don't count).
    var inMeetingWithOthers: Bool {
        today.contains { !$0.isAllDay && $0.isInProgress(now) && $0.otherAttendees > 0 }
    }

    private init() {
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            Task { @MainActor in await self?.reload() }
        }
    }

    func start() {
        guard loop == nil else { return }
        loop = Task { [weak self] in
            await self?.requestAccessIfNeeded()
            var ticks = 0
            while !Task.isCancelled {
                guard let self else { return }
                self.now = Date()
                if ticks % 10 == 0 { await self.reload() } // every 5 min
                self.publishLiveState()
                HubFocusTimer.shared.checkPlanEvents(self.today, now: self.now)
                ticks += 1
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }

    private func requestAccessIfNeeded() async {
        let status = EKEventStore.authorizationStatus(for: .event)
        if status == .fullAccess {
            authorized = true
        } else if status == .notDetermined {
            authorized = (try? await store.requestFullAccessToEvents()) ?? false
        } else {
            authorized = false
        }
    }

    func reload() async {
        guard authorized else { return }
        let startOfDay = Calendar.current.startOfDay(for: Date())
        let endOfDay = Calendar.current.date(byAdding: .day, value: 1, to: startOfDay)!
        today = events(from: startOfDay, to: endOfDay)
        now = Date()
        publishLiveState()
        await loadMonth(containing: displayedMonth)
    }

    func loadMonth(containing day: Date) async {
        guard authorized else { return }
        let calendar = Calendar.current
        guard let month = calendar.dateInterval(of: .month, for: day) else { return }
        // Pad a week either side so the grid's leading/trailing days get dots too.
        let start = calendar.date(byAdding: .day, value: -7, to: month.start)!
        let end = calendar.date(byAdding: .day, value: 7, to: month.end)!
        var byDay: [Date: [HubMeeting]] = [:]
        for event in events(from: start, to: end) {
            byDay[calendar.startOfDay(for: event.start), default: []].append(event)
        }
        monthEvents = byDay
    }

    private func publishLiveState() {
        let live = HubLiveState.shared
        let minutes = minutesToNext
        if live.minutesToNextMeeting != minutes { live.minutesToNextMeeting = minutes }
    }

    // MARK: Reading events

    private func events(from start: Date, to end: Date) -> [HubMeeting] {
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        let ignore = (UserDefaults.standard.string(forKey: Self.ignoreTitlesKey) ?? Self.defaultIgnoreTitles)
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
            .filter { !$0.isEmpty }

        return store.events(matching: predicate)
            .filter { event in
                if event.status == .canceled { return false }
                if Self.declined(event) { return false }
                let title = (event.title ?? "").lowercased()
                return !ignore.contains { title == $0 || title.hasPrefix($0 + " ") || title.hasPrefix($0 + ":") }
            }
            .sorted { $0.startDate < $1.startDate }
            .map { event in
                let others = (event.attendees ?? []).filter { !$0.isCurrentUser && $0.participantType != .room && $0.participantType != .resource }
                return HubMeeting(
                    id: (event.calendarItemExternalIdentifier ?? event.eventIdentifier ?? UUID().uuidString) + "\(event.startDate.timeIntervalSince1970)",
                    title: event.title ?? "Untitled",
                    start: event.startDate,
                    end: event.endDate,
                    isAllDay: event.isAllDay || Self.spansWholeDays(event),
                    calendarColor: Color(nsColor: event.calendar?.color ?? .systemBlue),
                    calendarTitle: event.calendar?.title ?? "",
                    location: event.location ?? "",
                    videoURL: Self.videoLink(in: event),
                    otherAttendees: others.count
                )
            }
    }

    /// Timed events that cover whole days (e.g. a Google "OOO" from midnight to midnight,
    /// or anything 24h or longer) behave like all-day events: they are not "the next meeting"
    /// and must not switch on Meeting mode.
    static func spansWholeDays(_ event: EKEvent) -> Bool {
        guard let start = event.startDate, let end = event.endDate else { return false }
        if end.timeIntervalSince(start) >= 24 * 60 * 60 { return true }
        let cal = Calendar.current
        return end > start && cal.startOfDay(for: start) == start && cal.startOfDay(for: end) == end
    }

    private static func declined(_ event: EKEvent) -> Bool {
        event.attendees?.first { $0.isCurrentUser }?.participantStatus == .declined
    }

    private static let videoPattern = try! NSRegularExpression(
        pattern: #"https?://(?:[a-z0-9-]+\.)*(?:meet\.google\.com/[a-z0-9-]+|zoom\.us/(?:j|my|w)/[^\s<>"']+|zoom\.us/[^\s<>"']*\?[^\s<>"']*|teams\.microsoft\.com/l/meetup-join/[^\s<>"']+|teams\.live\.com/meet/[^\s<>"']+|[a-z0-9-]+\.webex\.com/[^\s<>"']+)"#,
        options: [.caseInsensitive]
    )

    /// First Meet / Zoom / Teams / Webex link in the URL, location or notes.
    static func videoLink(in event: EKEvent) -> URL? {
        let sources = [event.url?.absoluteString, event.location, event.notes].compactMap { $0 }
        for text in sources {
            let range = NSRange(text.startIndex..., in: text)
            if let match = videoPattern.firstMatch(in: text, range: range), let r = Range(match.range, in: text) {
                let link = String(text[r]).trimmingCharacters(in: CharacterSet(charactersIn: ").,;>"))
                if let url = URL(string: link) { return url }
            }
        }
        return nil
    }

    // MARK: Actions

    func join(_ meeting: HubMeeting) {
        guard let url = meeting.videoURL else { return }
        NSWorkspace.shared.open(url)
    }

    /// Opens the call and the notes app. Granola has a documented new-note link;
    /// Wispr Flow has none, so we just launch it.
    func joinWithNotes(_ meeting: HubMeeting) {
        join(meeting)
        switch notesApp {
        case .granola:
            if let url = URL(string: "granola://new-document") { NSWorkspace.shared.open(url) }
        case .wispr:
            Self.launchApp(named: "Wispr Flow")
        case .none:
            break
        }
    }

    private static func launchApp(named name: String) {
        for folder in ["/Applications", "\(NSHomeDirectory())/Applications"] {
            let url = URL(fileURLWithPath: "\(folder)/\(name).app")
            if FileManager.default.fileExists(atPath: url.path) {
                NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
                return
            }
        }
    }

    func openCalendarApp() {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }
}

enum HubTimeFormat {
    static let time: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .none
        f.timeStyle = .short
        return f
    }()

    static func range(_ meeting: HubMeeting) -> String {
        meeting.isAllDay ? "All day" : "\(time.string(from: meeting.start)) – \(time.string(from: meeting.end))"
    }

    /// "in 12 min", "in 2 h 5 min", "now", "ends in 8 min"
    static func countdown(_ meeting: HubMeeting, now: Date) -> String {
        if meeting.isInProgress(now) {
            let left = Int((meeting.end.timeIntervalSince(now) / 60).rounded(.up))
            return "now · ends in \(left) min"
        }
        let minutes = meeting.minutesUntil(now)
        if minutes < 60 { return "in \(minutes) min" }
        return "in \(minutes / 60) h \(minutes % 60) min"
    }
}
