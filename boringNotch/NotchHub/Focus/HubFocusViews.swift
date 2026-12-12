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
            if !timer.isRunning {
                filled(timer.draftTitle.isEmpty ? "Start focus" : "Start: \(timer.draftTitle)", color: timer.category.color) {
                    timer.start()
                }
            } else if timer.phase.isBreak {
                outline(timer.isPaused ? "Resume" : "Pause") { timer.togglePause() }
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
                HubPaneLabel(text: timer.isRunning ? "\(timer.phase.label) · \(timer.profile.name)" : "Profile",
                             color: timer.isRunning ? timer.category.color : HubTheme.textTertiary)
                Spacer()
                if timer.isRunning {
                    Text("Session \(timer.completedInCycle % max(1, timer.profile.longBreakAfter) + 1) of \(timer.profile.longBreakAfter)")
                        .font(.system(size: 10))
                        .foregroundStyle(HubTheme.textTertiary)
                }
            }
            if !timer.isRunning { HubProfilePicker() }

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

    private var notesColumn: some View {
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
            TextField(timer.isRunning ? "Notes for this session" : "Start a session to take notes",
                      text: $timer.notes, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .foregroundStyle(HubTheme.textPrimary)
                .lineLimit(4...7)
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 8).fill(HubTheme.surface1))
                .disabled(!timer.isRunning)
        }
    }

    private var sessionsColumn: some View {
        VStack(alignment: .leading, spacing: 8) {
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
