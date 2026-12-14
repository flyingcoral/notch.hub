//
//  HubFocusTimer.swift
//  boringNotch
//
//  NotchHub: pomodoro engine (brief 6.3). Profile first, then category; both remembered.
//  End states: Completed, Stopped early (optional why), Extended +5. Every finished work
//  session is logged to Notion (queued offline, retried).
//

import AppKit
import Foundation

enum HubFocusPhase: String, Codable {
    case idle
    case work
    case shortBreak
    case longBreak

    var isBreak: Bool { self == .shortBreak || self == .longBreak }

    var label: String {
        switch self {
        case .idle: return "Ready"
        case .work: return "Focus"
        case .shortBreak: return "Short break"
        case .longBreak: return "Long break"
        }
    }
}

enum HubFocusOutcome: String, Codable {
    case completed = "Completed"
    case stoppedEarly = "Stopped early"
    case extended = "Extended"
}

struct HubFocusRecord: Codable, Identifiable, Hashable {
    var id = UUID()
    var title: String
    var profileName: String
    var categoryName: String
    var categoryColorHex: UInt32
    var start: Date
    var end: Date
    var plannedMinutes: Int
    var actualMinutes: Int
    var outcome: HubFocusOutcome
    var notes: String
    var thingsURL: String?
    var notionPageID: String?
}

@MainActor
final class HubFocusTimer: ObservableObject {
    static let shared = HubFocusTimer()

    private static let profileKey = "hub.focus.profile"
    private static let categoryKey = "hub.focus.category"
    private static let historyKey = "hub.focus.history"
    static let customEnabledKey = "hub.focus.custom.enabled"
    static let customWorkKey = "hub.focus.custom.work"
    static let customShortKey = "hub.focus.custom.short"
    static let customLongKey = "hub.focus.custom.long"
    static let customAfterKey = "hub.focus.custom.after"

    // Next session (prefilled by "▶ Focus" on a Things task)
    @Published var draftTitle = ""
    @Published var draftThingsURL: String?

    @Published var profile: FocusProfile { didSet { UserDefaults.standard.set(profile.id, forKey: Self.profileKey) } }
    @Published var category: FocusCategory { didSet { UserDefaults.standard.set(category.id, forKey: Self.categoryKey) } }

    // Running session
    @Published private(set) var phase: HubFocusPhase = .idle
    @Published private(set) var now = Date()
    @Published private(set) var isPaused = false
    @Published private(set) var title = ""
    @Published var notes = ""
    @Published private(set) var completedInCycle = 0
    /// When the last break ended or was skipped (Focus Guard treats the next 5 min as covered).
    private(set) var lastBreakEndedAt: Date?

    // After the session
    @Published private(set) var history: [HubFocusRecord] = []
    /// A stopped-early session waiting for the optional "why?".
    @Published private(set) var awaitingStopReason: HubFocusRecord?
    @Published var stopReason = ""

    private var endsAt: Date?
    private var pausedRemaining: TimeInterval?
    private var sessionStart: Date?
    private var plannedSeconds: TimeInterval = 0
    private var phaseSeconds: TimeInterval = 1
    private var thingsURL: String?
    private var wasExtended = false
    private var pausedAt: Date?
    private var pausedTotal: TimeInterval = 0
    private var ticker: Task<Void, Never>?

    var profiles: [FocusProfile] {
        var list = FocusProfile.defaults
        if UserDefaults.standard.bool(forKey: Self.customEnabledKey) {
            let d = UserDefaults.standard
            list.append(FocusProfile(
                id: "custom", name: "Custom",
                workMinutes: max(1, d.integer(forKey: Self.customWorkKey)),
                shortBreakMinutes: max(1, d.integer(forKey: Self.customShortKey)),
                longBreakMinutes: max(1, d.integer(forKey: Self.customLongKey)),
                longBreakAfter: max(1, d.integer(forKey: Self.customAfterKey))
            ))
        }
        return list
    }

    var categories: [FocusCategory] { FocusCategory.defaults }

    var remaining: TimeInterval {
        if let pausedRemaining { return pausedRemaining }
        guard let endsAt else { return TimeInterval(profile.workMinutes * 60) }
        return max(0, endsAt.timeIntervalSince(now))
    }

    /// 0 → 1 through the current phase.
    var progress: Double {
        guard phase != .idle else { return 0 }
        return min(1, max(0, 1 - remaining / phaseSeconds))
    }

    var isRunning: Bool { phase != .idle }
    var isWorking: Bool { phase == .work }

    var todaysRecords: [HubFocusRecord] {
        history.filter { Calendar.current.isDateInToday($0.start) }.sorted { $0.start > $1.start }
    }

    var todaysFocusMinutes: Int { todaysRecords.reduce(0) { $0 + $1.actualMinutes } }

    private init() {
        let d = UserDefaults.standard
        if d.object(forKey: Self.customWorkKey) == nil {
            d.set(40, forKey: Self.customWorkKey)
            d.set(8, forKey: Self.customShortKey)
            d.set(15, forKey: Self.customLongKey)
            d.set(3, forKey: Self.customAfterKey)
        }
        let savedProfile = d.string(forKey: Self.profileKey)
        let savedCategory = d.string(forKey: Self.categoryKey)
        profile = FocusProfile.defaults.first { $0.id == savedProfile } ?? .deep
        category = FocusCategory.defaults.first { $0.id == savedCategory } ?? FocusCategory.defaults[0]
        if savedProfile == "custom", let custom = profiles.first(where: { $0.id == "custom" }) {
            profile = custom
        }
        if let data = d.data(forKey: Self.historyKey),
           let saved = try? JSONDecoder().decode([HubFocusRecord].self, from: data) {
            history = saved
        }
    }

    // MARK: Entry points

    func prepare(title: String, thingsURL: String?) {
        draftTitle = title
        draftThingsURL = thingsURL
    }

    func clearDraft() {
        draftTitle = ""
        draftThingsURL = nil
    }

    /// ⌥⌘F: start when idle, otherwise pause / resume.
    func startOrTogglePause() {
        if phase == .idle { start() } else { togglePause() }
    }

    func start() {
        flushStopReason()
        let seconds = TimeInterval(profile.workMinutes * 60)
        title = draftTitle.isEmpty ? category.name : draftTitle
        thingsURL = draftThingsURL
        // Keep notes typed before Start: they describe what this session is for.
        clearDraft()
        sessionStart = Date()
        plannedSeconds = seconds
        wasExtended = false
        pausedTotal = 0
        begin(.work, seconds: seconds)
    }

    func togglePause() {
        guard phase != .idle else { return }
        if let paused = pausedRemaining {
            endsAt = Date().addingTimeInterval(paused)
            if let pausedAt { pausedTotal += Date().timeIntervalSince(pausedAt) }
            pausedAt = nil
            pausedRemaining = nil
            isPaused = false
            startTicker()
        } else {
            pausedRemaining = remaining
            pausedAt = Date()
            isPaused = true
            ticker?.cancel()
        }
    }

    /// Extended +5.
    func extend() {
        guard phase != .idle else { return }
        if let paused = pausedRemaining {
            pausedRemaining = paused + 300
        } else if let endsAt {
            self.endsAt = endsAt.addingTimeInterval(300)
        }
        phaseSeconds += 300
        if phase == .work { wasExtended = true }
    }

    /// Stopped early: log it, then ask "why?" (optional).
    func stop() {
        guard phase != .idle else { return }
        if phase == .work, let record = makeRecord(outcome: .stoppedEarly) {
            awaitingStopReason = record
            stopReason = ""
        }
        reset()
    }

    func skipBreak() {
        guard phase.isBreak else { return }
        lastBreakEndedAt = Date()
        reset()
    }

    /// Saves (or skips) the "why did you stop?" line and logs the session.
    func flushStopReason(save: Bool = true) {
        guard var record = awaitingStopReason else { return }
        let reason = stopReason.trimmingCharacters(in: .whitespacesAndNewlines)
        if save && !reason.isEmpty {
            record.notes = record.notes.isEmpty ? "Stopped: \(reason)" : "\(record.notes)\nStopped: \(reason)"
        }
        awaitingStopReason = nil
        stopReason = ""
        finish(record)
    }

    /// Notes edited after a session: update the record and its Notion row.
    func updateNotes(_ text: String, for recordID: UUID) {
        guard let index = history.firstIndex(where: { $0.id == recordID }) else { return }
        history[index].notes = text
        saveHistory()
        HubNotion.shared.updateNotes(for: history[index])
    }

    // MARK: Engine

    private func begin(_ next: HubFocusPhase, seconds: TimeInterval) {
        phase = next
        phaseSeconds = seconds
        pausedRemaining = nil
        pausedAt = nil
        isPaused = false
        now = Date()
        endsAt = now.addingTimeInterval(seconds)
        startTicker()
    }

    private func reset() {
        ticker?.cancel()
        phase = .idle
        endsAt = nil
        pausedRemaining = nil
        pausedAt = nil
        isPaused = false
        title = ""
        notes = ""
    }

    private func startTicker() {
        ticker?.cancel()
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self, !Task.isCancelled else { return }
                self.now = Date()
                if self.remaining <= 0 { self.phaseEnded() }
            }
        }
    }

    private func phaseEnded() {
        ticker?.cancel()
        NSSound(named: NSSound.Name("Glass"))?.play()
        if phase == .work {
            if let record = makeRecord(outcome: wasExtended ? .extended : .completed) {
                finish(record)
            }
            completedInCycle += 1
            let long = completedInCycle % max(1, profile.longBreakAfter) == 0
            begin(long ? .longBreak : .shortBreak,
                  seconds: TimeInterval((long ? profile.longBreakMinutes : profile.shortBreakMinutes) * 60))
        } else {
            lastBreakEndedAt = Date()
            reset()
        }
    }

    private func makeRecord(outcome: HubFocusOutcome) -> HubFocusRecord? {
        guard let sessionStart else { return nil }
        let end = Date()
        let paused = pausedTotal + (pausedAt.map { end.timeIntervalSince($0) } ?? 0)
        let actual = Int((end.timeIntervalSince(sessionStart) - paused) / 60.0 + 0.5)
        return HubFocusRecord(
            title: title,
            profileName: profile.name,
            categoryName: category.name,
            categoryColorHex: category.colorHex,
            start: sessionStart,
            end: end,
            plannedMinutes: Int(plannedSeconds / 60),
            actualMinutes: max(0, actual),
            outcome: outcome,
            notes: notes.trimmingCharacters(in: .whitespacesAndNewlines),
            thingsURL: thingsURL
        )
    }

    private func finish(_ record: HubFocusRecord) {
        history.append(record)
        if history.count > 300 { history.removeFirst(history.count - 300) }
        saveHistory()
        HubNotion.shared.log(record)
    }

    /// Called by HubNotion once the row exists, so later note edits can patch it.
    func setNotionPageID(_ pageID: String, for recordID: UUID) {
        guard let index = history.firstIndex(where: { $0.id == recordID }) else { return }
        history[index].notionPageID = pageID
        saveHistory()
    }

    private func saveHistory() {
        if let data = try? JSONEncoder().encode(history) {
            UserDefaults.standard.set(data, forKey: Self.historyKey)
        }
    }
}
