//
//  HubMeetingViews.swift
//  boringNotch
//
//  NotchHub: Next meeting pane on Home and the Calendar tab (agenda + month grid).
//

import SwiftUI

/// Join (filled) and Join + Notes (outline). Hidden when the event has no video link.
struct HubJoinButtons: View {
    let meeting: HubMeeting
    @ObservedObject var meetings = HubMeetings.shared
    var compact = false

    var body: some View {
        if meeting.videoURL != nil {
            HStack(spacing: 6) {
                button("Join", filled: true) { meetings.join(meeting) }
                if meetings.notesApp != .none && !compact {
                    button("Join + \(meetings.notesApp.rawValue)", filled: false) { meetings.joinWithNotes(meeting) }
                }
            }
        }
    }

    private func button(_ title: String, filled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.white)
                .lineLimit(1)
                .padding(.horizontal, compact ? 9 : 12)
                .frame(height: compact ? 22 : 26)
                .background(Capsule().fill(filled ? HubTheme.meeting : Color.clear))
                .overlay(Capsule().strokeBorder(filled ? Color.clear : HubTheme.surface3, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

struct HubWeekDay: Identifiable {
    let id: Int
    let date: Date
    let letter: String
    let number: Int
    let isToday: Bool
}

enum HubWeek {
    static func days(containing day: Date = Date()) -> [HubWeekDay] {
        let calendar = HubMonth.calendar // first weekday follows the Mac's setting
        guard let interval = calendar.dateInterval(of: .weekOfYear, for: day) else { return [] }
        let formatter = DateFormatter()
        formatter.dateFormat = "EEEEE"
        return (0..<7).compactMap { offset in
            guard let date = calendar.date(byAdding: .day, value: offset, to: interval.start) else { return nil }
            return HubWeekDay(
                id: offset,
                date: calendar.startOfDay(for: date),
                letter: formatter.string(from: date),
                number: calendar.component(.day, from: date),
                isToday: calendar.isDateInToday(date)
            )
        }
    }
}

// MARK: - Home pane

struct HubMeetingPane: View {
    @ObservedObject var meetings = HubMeetings.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                if let next = meetings.next {
                    HubPaneLabel(text: "Next · \(HubTimeFormat.countdown(next, now: meetings.now))", color: HubTheme.meeting)
                } else {
                    HubPaneLabel(text: "Next meeting", color: HubTheme.meeting)
                }
                Spacer()
                HubQuietButton()
            }

            if !meetings.authorized {
                Text("Allow Calendar access for Notch Hub in System Settings → Privacy & Security → Calendars.")
                    .font(.system(size: 11))
                    .foregroundStyle(HubTheme.textTertiary)
                    .lineLimit(3)
            } else if let next = meetings.next {
                VStack(alignment: .leading, spacing: 2) {
                    Text(next.title)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(HubTheme.textPrimary)
                        .lineLimit(1)
                    Text(detail(next))
                        .font(.system(size: 11))
                        .foregroundStyle(HubTheme.textTertiary)
                        .lineLimit(1)
                }
                HubJoinButtons(meeting: next)
            } else {
                Text("No more meetings today.")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(HubTheme.textSecondary)
            }

            HStack(spacing: 3) {
                ForEach(HubWeek.days()) { day in
                    Button {
                        meetings.selectedDay = day.date
                        BoringViewCoordinator.shared.currentView = .calendar
                    } label: {
                        VStack(spacing: 1) {
                            Text(day.letter)
                                .font(.system(size: 8))
                                .foregroundStyle(HubTheme.textTertiary)
                            Text("\(day.number)")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(day.isToday ? Color.white : HubTheme.textSecondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                        .background(
                            RoundedRectangle(cornerRadius: 7)
                                .fill(day.isToday ? HubTheme.meeting : Color.clear)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func detail(_ meeting: HubMeeting) -> String {
        var parts = [HubTimeFormat.range(meeting)]
        if let provider = meeting.provider { parts.append(provider) }
        if meeting.otherAttendees > 0 { parts.append("\(meeting.otherAttendees + 1) people") }
        return parts.joined(separator: " · ")
    }
}

/// Quiet 1h (wired in M6).
struct HubQuietButton: View {
    @ObservedObject var quiet = HubQuiet.shared

    var body: some View {
        Button {
            quiet.toggle()
        } label: {
            Label(quiet.isActive ? "Quiet on" : "Quiet 1h", systemImage: "moon.fill")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(HubTheme.textSecondary)
                .padding(.horizontal, 8)
                .frame(height: 20)
                .background(Capsule().fill(HubTheme.surface2))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Calendar tab

struct HubCalendarView: View {
    @ObservedObject var meetings = HubMeetings.shared

    var body: some View {
        HStack(alignment: .top, spacing: HubTheme.paneSpacing) {
            agenda
                .frame(maxWidth: .infinity, alignment: .topLeading)
            HubPaneDivider()
            HubMonthGrid(cellHeight: 26) // HubMonthGrid.swift, shared with the Home calendar pane
                .frame(width: 300, alignment: .topLeading)
        }
        .padding(.horizontal, 10)
        .padding(.top, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .task {
            await meetings.loadMonth(containing: meetings.displayedMonth)
        }
    }

    // Agenda for the selected day

    private var agenda: some View {
        let events = meetings.monthEvents[meetings.selectedDay] ?? []
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(meetings.selectedDay.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(HubTheme.destructive)
                Spacer()
                Button("Open Calendar") { meetings.openCalendarApp() }
                    .buttonStyle(.plain)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(HubTheme.textTertiary)
            }
            if events.isEmpty {
                Text(meetings.authorized ? "Nothing scheduled." : "Calendar access is off.")
                    .font(.system(size: 12))
                    .foregroundStyle(HubTheme.textTertiary)
            }
            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 6) {
                    ForEach(events) { event in
                        agendaRow(event)
                    }
                }
            }
        }
    }

    private func agendaRow(_ event: HubMeeting) -> some View {
        let past = event.end < meetings.now
        return HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 2)
                .fill(event.calendarColor)
                .frame(width: 4)
            VStack(alignment: .leading, spacing: 2) {
                Text(event.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(past ? HubTheme.textTertiary : HubTheme.textPrimary)
                    .lineLimit(1)
                Text([HubTimeFormat.range(event), event.provider ?? (event.location.isEmpty ? nil : event.location)]
                        .compactMap { $0 }.joined(separator: " · "))
                    .font(.system(size: 10))
                    .foregroundStyle(HubTheme.textTertiary)
                    .lineLimit(1)
            }
            Spacer(minLength: 6)
            if !past && !event.isAllDay {
                HubJoinButtons(meeting: event, compact: true)
                if event.videoURL == nil && event.otherAttendees == 0 {
                    HubPlanBlockButton(event: event)
                }
            }
        }
        .frame(height: 36)
    }
}

/// "▶ Focus" on a solo calendar block: opens the Focus tab's planner for it.
struct HubPlanBlockButton: View {
    let event: HubMeeting
    @ObservedObject var timer = HubFocusTimer.shared

    var body: some View {
        Button {
            timer.planBlock(for: event)
            BoringViewCoordinator.shared.currentView = .focus
        } label: {
            Label("Focus", systemImage: "play.fill")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(HubTheme.textPrimary)
                .padding(.horizontal, 9)
                .frame(height: 22)
                .background(Capsule().fill(HubTheme.surface2))
        }
        .buttonStyle(.plain)
        .disabled(timer.isRunning)
        .help("Plan this block as focus rounds")
    }
}
