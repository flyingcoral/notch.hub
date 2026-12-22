//
//  HubFocusViews.swift
//  boringNotch
//
//  NotchHub: Focus pane on Home and the full Focus tab (brief 6.3).
//

import SwiftUI

/// 25/5 · 50/10 (· Custom) buttons.
struct HubProfilePicker: View {
    @ObservedObject var timer = HubFocusTimer.shared

    var body: some View {
        HStack(spacing: 6) {
            ForEach(timer.profiles) { option in
                HubPill(label: option.id == "custom" ? "Custom \(option.shortLabel)" : option.shortLabel,
                        selected: option == timer.profile) {
                    timer.profile = option
                }
            }
        }
        .disabled(timer.isRunning)
        .opacity(timer.isRunning ? 0.4 : 1)
    }
}

struct HubCategoryPicker: View {
    @ObservedObject var timer = HubFocusTimer.shared

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 5) {
                ForEach(timer.categories) { option in
                    HubPill(label: option.name, selected: option == timer.category, dotColor: option.color) {
                        timer.category = option
                    }
                }
                Color.clear.frame(width: 16, height: 1)
            }
            // Inset so the selected pill's outline isn't cut by the scroll view's edge.
            .padding(.horizontal, 2)
            .padding(.vertical, 1)
        }
        .scrollClipDisabled()
        .hubTrailingFade()
        .disabled(timer.isRunning)
        .opacity(timer.isRunning ? 0.4 : 1)
    }
}

/// Start / Pause · +5 · Stop, or Skip break.
struct HubFocusControls: View {
    @ObservedObject var timer = HubFocusTimer.shared
    var large = false

    var body: some View {
        HStack(spacing: 6) {
            if !timer.isRunning, let plan = timer.planDraft {
                filled("Start block · \(plan.rounds.count) round\(plan.rounds.count == 1 ? "" : "s")", color: timer.category.color) {
                    timer.startPlan()
                }
                .disabled(plan.rounds.isEmpty)
                outline("Cancel") { timer.cancelPlan() }
            } else if !timer.isRunning {
                filled(timer.draftTitle.isEmpty ? "Start focus" : "Start: \(timer.draftTitle)", color: timer.category.color) {
                    timer.start()
                }
                if large {
                    outline("Plan a block") { timer.planBlock() }
                }
            } else if timer.phase.isBreak {
                if timer.canKeepWorking && !timer.isPaused {
                    // Back to the round that just ended, as the same session.
                    filled("Work +5", color: timer.category.color) { timer.keepWorking(minutes: 5) }
                    if large {
                        outline("Work +10") { timer.keepWorking(minutes: 10) }
                    }
                } else {
                    outline(timer.isPaused ? "Resume" : "Pause") { timer.togglePause() }
                }
                outline("Skip break") { timer.skipBreak() }
            } else {
                filled(timer.isPaused ? "Resume" : "Pause", color: timer.category.color) { timer.togglePause() }
                outline("+5") { timer.extend() }
                outline("Stop", tint: HubTheme.destructive) { timer.stop() }
            }
        }
    }

    private func filled(_ title: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: large ? 13 : 12, weight: .bold))
                .lineLimit(1)
                .foregroundStyle(Color.black)
                .padding(.horizontal, 14)
                .frame(height: large ? 32 : 28)
                .background(Capsule().fill(color))
        }
        .buttonStyle(.plain)
    }

    private func outline(_ title: String, tint: Color = HubTheme.textSecondary, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: large ? 13 : 12, weight: .semibold))
                .foregroundStyle(tint)
                .padding(.horizontal, 12)
                .frame(height: large ? 32 : 28)
                .background(Capsule().fill(HubTheme.surface2))
        }
        .buttonStyle(.plain)
    }
}

/// "Stopped early: why?" — optional one-liner.
struct HubStopReasonPrompt: View {
    @ObservedObject var timer = HubFocusTimer.shared

    var body: some View {
        if timer.awaitingStopReason != nil {
            VStack(alignment: .leading, spacing: 6) {
                Text("Stopped early. Why? (optional)")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(HubTheme.textSecondary)
                HStack(spacing: 6) {
                    TextField("e.g. pulled into a call", text: $timer.stopReason)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .padding(.horizontal, 8)
                        .frame(height: 26)
                        .background(RoundedRectangle(cornerRadius: 7).fill(HubTheme.surface2))
                        .onSubmit { timer.flushStopReason() }
                    Button("Log") { timer.flushStopReason() }
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(HubTheme.textPrimary)
                    Button("Skip") { timer.flushStopReason(save: false) }
                        .buttonStyle(.plain)
                        .font(.system(size: 11))
                        .foregroundStyle(HubTheme.textTertiary)
                }
            }
            .onDisappear { timer.flushStopReason() }
        }
    }
}

// MARK: - Home pane

struct HubFocusPane: View {
    @ObservedObject var timer = HubFocusTimer.shared
    @ObservedObject var guardian = HubFocusGuard.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if guardian.isNudging && !timer.isRunning {
                HubNudgeBanner()
            } else if timer.isRunning {
                HStack(spacing: 6) {
                    Circle().fill(timer.category.color).frame(width: 7, height: 7)
                    Text(timer.phase.isBreak ? timer.phase.label : timer.title)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(HubTheme.textSecondary)
                        .lineLimit(1)
                }
                .frame(height: 22)
            } else {
                HubProfilePicker()
            }

            Text(FocusFormat.clock(timer.remaining))
                .font(.system(size: 42, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(timer.phase.isBreak ? HubTheme.textSecondary : timer.category.color)
                .opacity(timer.isPaused ? 0.5 : 1)

            if timer.awaitingStopReason != nil {
                HubStopReasonPrompt()
            } else {
                if !timer.isRunning { HubCategoryPicker() }
                HubFocusControls()
            }
        }
        .hubReleasesKeyboardOnDisappear()
    }
}

// MARK: - Focus tab

struct HubFocusView: View {
    @ObservedObject var timer = HubFocusTimer.shared
    @ObservedObject var notion = HubNotion.shared

    var body: some View {
        HStack(alignment: .top, spacing: HubTheme.paneSpacing) {
            timerColumn
                .frame(width: 330, alignment: .topLeading)
            HubPaneDivider()
            notesColumn
                .frame(maxWidth: .infinity, alignment: .topLeading)
            HubPaneDivider()
            sessionsColumn
                .frame(width: 250, alignment: .topLeading)
        }
        .padding(.horizontal, 8)
        .padding(.top, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .hubReleasesKeyboardOnDisappear()
        .task { await notion.flush() }
    }

    private var timerColumn: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                HubPaneLabel(text: timer.isRunning ? "\(timer.phase.label) · \(timer.profile.name)" : (timer.planDraft != nil ? "Block · first round" : "Profile"),
                             color: timer.isRunning ? timer.category.color : HubTheme.textTertiary)
                Spacer()
                if let plan = timer.activePlan {
                    Text("Round \(timer.roundIndex + 1) of \(plan.rounds.count) · \(plan.name)")
                        .font(.system(size: 10))
                        .foregroundStyle(HubTheme.textTertiary)
                        .lineLimit(1)
                } else if timer.isRunning {
                    Text("Session \(timer.completedInCycle % max(1, timer.profile.longBreakAfter) + 1) of \(timer.profile.longBreakAfter)")
                        .font(.system(size: 10))
                        .foregroundStyle(HubTheme.textTertiary)
                }
            }
            if !timer.isRunning && timer.planDraft == nil { HubProfilePicker() }

            Text(FocusFormat.clock(timer.remaining))
                .font(.system(size: 72, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(timer.phase.isBreak ? HubTheme.textSecondary : timer.category.color)
                .opacity(timer.isPaused ? 0.5 : 1)
                .frame(height: 80)

            ProgressView(value: timer.progress)
                .tint(timer.category.color)
                .opacity(timer.isRunning ? 1 : 0)

            if !timer.isRunning { HubCategoryPicker() }
            HubFocusControls(large: true)
        }
    }

    @ViewBuilder
    private var notesColumn: some View {
        if timer.planDraft != nil && !timer.isRunning {
            HubBlockPlanner()
        } else {
            sessionNotesColumn
        }
    }

    private var sessionNotesColumn: some View {
        VStack(alignment: .leading, spacing: 8) {
            if timer.awaitingStopReason != nil {
                HubStopReasonPrompt()
            }
            HubPaneLabel(text: "Working on")
            if timer.isRunning {
                Text(timer.title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(HubTheme.textPrimary)
                    .lineLimit(2)
            } else {
                TextField("Untitled (uses the category name)", text: $timer.draftTitle)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(HubTheme.textPrimary)
                if timer.draftThingsURL != nil {
                    HStack(spacing: 6) {
                        Label("Linked to a Things task", systemImage: "link")
                            .font(.system(size: 10))
                            .foregroundStyle(HubTheme.textTertiary)
                        Button("Clear") { timer.clearDraft() }
                            .buttonStyle(.plain)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(HubTheme.textSecondary)
                    }
                }
            }

            HubPaneLabel(text: "Notes")
            TextField(timer.isRunning ? "Notes for this session" : "What you plan to do (optional)",
                      text: $timer.notes, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .foregroundStyle(HubTheme.textPrimary)
                .lineLimit(4...7)
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 8).fill(HubTheme.surface1))
        }
    }

    private var sessionsColumn: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !timer.isRunning && timer.planDraft == nil {
                HubUpNextBlocks()
            }
            HStack {
                HubPaneLabel(text: "Today")
                Spacer()
                Text("\(timer.todaysFocusMinutes) min")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(HubTheme.textSecondary)
            }
            notionStatus
            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(timer.todaysRecords) { record in
                        HubSessionRow(record: record)
                    }
                }
            }
            if timer.todaysRecords.isEmpty {
                Text("No sessions yet today.")
                    .font(.system(size: 11))
                    .foregroundStyle(HubTheme.textTertiary)
            }
        }
    }

    @ViewBuilder
    private var notionStatus: some View {
        if let error = notion.lastError {
            Text(notion.pendingCount > 0 ? "\(notion.pendingCount) waiting for Notion. \(error)" : error)
                .font(.system(size: 10))
                .foregroundStyle(HubTheme.destructive)
                .lineLimit(3)
        } else if notion.pendingCount > 0 {
            Text("\(notion.pendingCount) waiting for Notion")
                .font(.system(size: 10))
                .foregroundStyle(HubTheme.textTertiary)
        }
    }
}

/// One finished session; click to edit its notes (updates the Notion row).
struct HubSessionRow: View {
    let record: HubFocusRecord
    @State private var editing = false
    @State private var draft = ""

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.timeStyle = .short
        f.dateStyle = .none
        return f
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Circle().fill(Color(hubHex: record.categoryColorHex)).frame(width: 7, height: 7)
                Text(record.title)
                    .font(.system(size: 12))
                    .foregroundStyle(HubTheme.textPrimary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text("\(record.actualMinutes)m")
                    .font(.system(size: 10, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(record.outcome == .stoppedEarly ? HubTheme.destructive : HubTheme.textSecondary)
            }
            HStack(spacing: 6) {
                Text("\(Self.timeFormatter.string(from: record.start)) · \(record.outcome.rawValue)")
                    .font(.system(size: 9))
                    .foregroundStyle(HubTheme.textTertiary)
                Spacer()
                Button(editing ? "Save" : (record.notes.isEmpty ? "Add notes" : "Notes")) {
                    if editing {
                        HubFocusTimer.shared.updateNotes(draft, for: record.id)
                    } else {
                        draft = record.notes
                    }
                    editing.toggle()
                }
                .buttonStyle(.plain)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(HubTheme.textSecondary)
            }
            if editing {
                TextField("Notes", text: $draft, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11))
                    .lineLimit(2...4)
                    .padding(6)
                    .background(RoundedRectangle(cornerRadius: 6).fill(HubTheme.surface2))
            }
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 8).fill(HubTheme.surface1))
    }
}

// MARK: - Block planner

/// Split a block (a calendar event or a length you pick) into 50/10 and 25/5 rounds,
/// each optionally for a task. Rounds then run back to back.
struct HubBlockPlanner: View {
    @ObservedObject var timer = HubFocusTimer.shared

    var body: some View {
        if let plan = timer.planDraft {
            let planned = timer.plannedMinutes(plan)
            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .firstTextBaseline) {
                    Text(plan.name)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(HubTheme.textPrimary)
                        .lineLimit(1)
                    Spacer(minLength: 6)
                    Text(header(plan))
                        .font(.system(size: 10))
                        .foregroundStyle(HubTheme.textTertiary)
                        .lineLimit(1)
                }

                if plan.eventID == nil {
                    HStack(spacing: 5) {
                        ForEach([60, 90, 120, 180], id: \.self) { minutes in
                            HubPill(label: minutes % 60 == 0 ? "\(minutes / 60)h" : "\(minutes / 60)h \(minutes % 60)m",
                                    selected: plan.availableMinutes == minutes) {
                                timer.resizeDraft(minutes: minutes)
                            }
                        }
                    }
                }

                HStack(spacing: 6) {
                    ForEach(timer.profiles) { option in
                        Button { timer.addRound(profileID: option.id) } label: {
                            Text("+ \(option.shortLabel)")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(HubTheme.textPrimary)
                                .padding(.horizontal, 9)
                                .frame(height: 22)
                                .background(Capsule().fill(HubTheme.surface2))
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer(minLength: 6)
                    Text("\(planned) of \(plan.availableMinutes) min")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(planned > plan.availableMinutes ? HubTheme.destructive : HubTheme.textSecondary)
                }

                ProgressView(value: Double(min(planned, max(1, plan.availableMinutes))), total: Double(max(1, plan.availableMinutes)))
                    .tint(planned > plan.availableMinutes ? HubTheme.destructive : timer.category.color)

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 4) {
                        ForEach(Array(plan.rounds.enumerated()), id: \.element.id) { index, round in
                            row(index: index, round: round)
                        }
                    }
                }
                Text("Tip: ▶ Focus on a task fills the next empty round.")
                    .font(.system(size: 9))
                    .foregroundStyle(HubTheme.textTertiary)
            }
        }
    }

    private func header(_ plan: HubFocusPlan) -> String {
        guard let start = plan.start, let end = plan.end else { return "\(plan.availableMinutes) min" }
        return "\(HubTimeFormat.time.string(from: start)) – \(HubTimeFormat.time.string(from: end)) · \(plan.availableMinutes) min left"
    }

    private func row(index: Int, round: HubFocusRound) -> some View {
        HStack(spacing: 6) {
            Text("\(index + 1)")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(HubTheme.textTertiary)
                .frame(width: 12)
            Text(timer.profile(id: round.profileID).shortLabel)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(HubTheme.textSecondary)
                .padding(.horizontal, 6)
                .frame(height: 18)
                .background(Capsule().fill(HubTheme.surface2))
            TextField("What for? (optional)", text: titleBinding(round.id))
                .textFieldStyle(.plain)
                .font(.system(size: 11))
                .foregroundStyle(HubTheme.textPrimary)
            if round.thingsURL != nil {
                Image(systemName: "link")
                    .font(.system(size: 9))
                    .foregroundStyle(HubTheme.textTertiary)
            }
            Button { timer.removeRound(round.id) } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(HubTheme.textTertiary)
                    .frame(width: 16, height: 16)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 6)
        .frame(height: 24)
        .background(RoundedRectangle(cornerRadius: 6).fill(HubTheme.surface1))
    }

    private func titleBinding(_ id: UUID) -> Binding<String> {
        Binding(
            get: { timer.planDraft?.rounds.first { $0.id == id }?.title ?? "" },
            set: { text in
                guard let i = timer.planDraft?.rounds.firstIndex(where: { $0.id == id }) else { return }
                timer.planDraft?.rounds[i].title = text
                if text.isEmpty { timer.planDraft?.rounds[i].thingsURL = nil }
            }
        )
    }
}

/// Upcoming solo calendar blocks today, each with ▶ Focus to plan it as rounds.
/// Lets you start a block from the Focus tab without opening Calendar.
struct HubUpNextBlocks: View {
    @ObservedObject var meetings = HubMeetings.shared

    private var blocks: [HubMeeting] {
        Array(meetings.today
            .filter { !$0.isAllDay && $0.end > meetings.now && $0.videoURL == nil && $0.otherAttendees == 0 }
            .sorted { $0.start < $1.start }
            .prefix(3))
    }

    var body: some View {
        if !blocks.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                HubPaneLabel(text: "Up next · calendar")
                ForEach(blocks) { event in
                    HStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(event.calendarColor)
                            .frame(width: 3, height: 24)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(event.title)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(HubTheme.textPrimary)
                                .lineLimit(1)
                            Text(event.isInProgress(meetings.now) ? "Now · \(HubTimeFormat.range(event))" : HubTimeFormat.range(event))
                                .font(.system(size: 10))
                                .foregroundStyle(HubTheme.textTertiary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        HubPlanBlockButton(event: event)
                    }
                }
            }
        }
    }
}
