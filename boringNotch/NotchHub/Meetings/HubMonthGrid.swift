//
//  HubMonthGrid.swift
//  boringNotch
//
//  NotchHub: browsable month calendar. One grid, used twice: the Calendar pane on Home
//  (in place of the Things Today pane, switchable in Settings → Notch Hub → Meetings) and
//  the Calendar tab next to the day's agenda.
//  Week rows start on the Mac's first weekday (System Settings → General → Language & Region).
//

import AppKit
import SwiftUI

/// true: Home shows the month calendar. false: Home shows the Things Today pane.
let hubHomeCalendarKey = "hub.home.calendar"

enum HubMonth {
    /// The Mac's own calendar, so the first weekday follows System Settings.
    static var calendar: Calendar { Calendar.current }

    static func start(of date: Date) -> Date {
        calendar.dateInterval(of: .month, for: date)?.start ?? calendar.startOfDay(for: date)
    }

    /// Whole weeks covering the month: 4 to 6 rows of 7 days.
    static func gridDays(for month: Date) -> [Date] {
        let cal = calendar
        guard let interval = cal.dateInterval(of: .month, for: month),
              let firstWeek = cal.dateInterval(of: .weekOfYear, for: interval.start),
              let lastDay = cal.date(byAdding: .day, value: -1, to: interval.end),
              let lastWeek = cal.dateInterval(of: .weekOfYear, for: lastDay) else { return [] }
        let count = cal.dateComponents([.day], from: firstWeek.start, to: lastWeek.end).day ?? 42
        return (0..<count).compactMap { cal.date(byAdding: .day, value: $0, to: firstWeek.start) }
            .map { cal.startOfDay(for: $0) }
    }

    /// "M T W T F S S", rotated to the first weekday.
    static func weekdayLetters() -> [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let first = calendar.firstWeekday - 1
        return (0..<7).map { symbols[(first + $0) % 7] }
    }

    /// Hover text for a day: the date, then up to 6 events.
    static func summary(_ day: Date, events: [HubMeeting]) -> String {
        let heading = day.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        guard !events.isEmpty else { return "\(heading) · nothing scheduled" }
        var lines = ["\(heading) · \(events.count) event\(events.count == 1 ? "" : "s")"]
        for event in events.prefix(6) {
            let time = event.isAllDay ? "All day" : HubTimeFormat.time.string(from: event.start)
            lines.append("\(time)  \(event.title)")
        }
        if events.count > 6 { lines.append("+\(events.count - 6) more") }
        return lines.joined(separator: "\n")
    }
}

struct HubMonthGrid: View {
    @ObservedObject var meetings = HubMeetings.shared
    /// Home pane: smaller header and cells, no selected-day highlight.
    var compact = false
    var cellHeight: CGFloat = 26
    /// Runs after a day is clicked (Home uses it to open the Calendar tab).
    var onPick: ((Date) -> Void)? = nil

    private var calendar: Calendar { HubMonth.calendar }

    var body: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 7)
        VStack(alignment: .leading, spacing: compact ? 4 : 6) {
            header
            LazyVGrid(columns: columns, spacing: 1) {
                ForEach(Array(HubMonth.weekdayLetters().enumerated()), id: \.offset) { _, letter in
                    Text(letter)
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(HubTheme.textTertiary)
                        .frame(height: 12)
                }
                ForEach(HubMonth.gridDays(for: meetings.displayedMonth), id: \.self) { day in
                    dayCell(day)
                }
            }
        }
        .background(HubMonthSwipeMarker()) // two-finger sideways swipe moves the month (HubTabSwipe.swift)
    }

    private var header: some View {
        let onThisMonth = calendar.isDate(meetings.displayedMonth, equalTo: Date(), toGranularity: .month)
        return HStack(spacing: 2) {
            if compact {
                HubPaneLabel(text: meetings.displayedMonth.formatted(.dateTime.month(.wide).year()), color: HubTheme.textSecondary)
            } else {
                Text(meetings.displayedMonth.formatted(.dateTime.month(.wide).year()))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(HubTheme.textPrimary)
            }
            Spacer(minLength: 4)
            if !onThisMonth || !compact {
                Button("Today") { meetings.showToday() }
                    .buttonStyle(.plain)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(HubTheme.meeting)
                    .help("Back to this month")
            }
            monthButton("chevron.left", by: -1, help: "Previous month")
            monthButton("chevron.right", by: 1, help: "Next month")
        }
    }

    private func monthButton(_ symbol: String, by months: Int, help: String) -> some View {
        Button {
            meetings.showMonth(by: months)
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(HubTheme.textSecondary)
                .frame(width: 20, height: 18)
                .background(Circle().fill(HubTheme.surface2))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private func dayCell(_ day: Date) -> some View {
        let inMonth = calendar.isDate(day, equalTo: meetings.displayedMonth, toGranularity: .month)
        let isToday = calendar.isDateInToday(day)
        let isSelected = !compact && calendar.isDate(day, inSameDayAs: meetings.selectedDay)
        let events = meetings.monthEvents[day] ?? []
        let dots = min(events.filter { !$0.isAllDay }.count, 3)
        let numberColor: Color = isToday ? .white : (inMonth ? HubTheme.textSecondary : HubTheme.textTertiary.opacity(0.45))
        return Button {
            meetings.selectedDay = day
            onPick?(day)
        } label: {
            VStack(spacing: 2) {
                Text("\(calendar.component(.day, from: day))")
                    .font(.system(size: compact ? 11 : 12, weight: isToday ? .bold : .regular))
                    .monospacedDigit()
                    .foregroundStyle(numberColor)
                HStack(spacing: 2) {
                    ForEach(0..<dots, id: \.self) { _ in
                        Circle()
                            .fill(isToday ? Color.white : HubTheme.meeting)
                            .frame(width: 3, height: 3)
                    }
                }
                .frame(height: 3)
                .opacity(inMonth ? 1 : 0.5)
            }
            .frame(maxWidth: .infinity)
            .frame(height: cellHeight)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(isToday ? HubTheme.meeting.opacity(0.9) : (isSelected ? HubTheme.surface3 : Color.clear))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(HubMonth.summary(day, events: events))
    }
}

// MARK: - Home pane

/// Month calendar on Home. Click a day to see its agenda in the Calendar tab.
struct HubCalendarPane: View {
    @ObservedObject var meetings = HubMeetings.shared

    var body: some View {
        HubMonthGrid(compact: true, cellHeight: 24) { _ in
            HubTabs.open(.calendar)
        }
        .onAppear {
            // Each time the notch opens on Home, start from this month.
            let thisMonth = HubMonth.start(of: Date())
            if meetings.displayedMonth != thisMonth { meetings.displayedMonth = thisMonth }
        }
    }
}

// MARK: - Swipe area

/// Marks where the month grid is, so the notch's swipe handler (HubTabSwipe.swift) can turn
/// a sideways swipe over it into a month change. Invisible and never takes clicks.
final class HubMonthSwipeArea: NSView {
    private static let live = NSHashTable<HubMonthSwipeArea>.weakObjects()

    static func contains(_ event: NSEvent, in window: NSWindow) -> Bool {
        live.allObjects.contains { area in
            area.window === window && !area.isHiddenOrHasHiddenAncestor
                && area.convert(area.bounds, to: nil).contains(event.locationInWindow)
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { Self.live.add(self) } else { Self.live.remove(self) }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

struct HubMonthSwipeMarker: NSViewRepresentable {
    func makeNSView(context: Context) -> HubMonthSwipeArea { HubMonthSwipeArea() }
    func updateNSView(_ nsView: HubMonthSwipeArea, context: Context) {}
}
