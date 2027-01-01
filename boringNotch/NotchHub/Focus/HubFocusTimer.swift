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

    // Planned blocks: rounds that run back to back (e.g. a "Plan" calendar event).
    static let planCalendarKey = "hub.focus.planCalendar"
    static let planAskKey = "hub.focus.planAsk"
    static let defaultPlanCalendar = "Plan"
    /// The block being planned (shown in the Focus tab's planner).
    @Published var planDraft: HubFocusPlan?
    /// The block that is running.
    @Published private(set) var activePlan: HubFocusPlan?
    @Published private(set) var roundIndex = 0
    private var profileBeforePlan: FocusProfile?
    private var askedEventIDs: Set<String> = []
    private var pingedEventIDs: Set<String> = []
    static let pingKey = "hub.focus.eventPing"
    static let pingAllKey = "hub.focus.eventPingAll"

    @Published var profile: FocusProfile {
        didSet {
            UserDefaults.standard.set(profile.id, forKey: Self.profileKey)
            UserDefaults.standard.set(Self.dayStamp(Date()), forKey: Self.profileDayKey)
        }
    }
    /// The day the profile was last chosen. Each new day starts on the 50/10 default (Deep).
    private static let profileDayKey = "hub.focus.profileDay"

    private static func dayStamp(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return "\(c.year ?? 0)-\(c.month ?? 0)-\(c.day ?? 0)"
    }

    /// Back to 50/10 when the profile was picked on an earlier day and nothing is running or planned.
    func applyDailyDefault() {
        guard !isRunning, planDraft == nil, activePlan == nil, profile.id != FocusProfile.deep.id else { return }
        let day = UserDefaults.standard.string(forKey: Self.profileDayKey)
        if day != Self.dayStamp(Date()) { profile = .deep }
    }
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
    /// The round that just ended, held during its break so "Work +5" can reopen it
    /// as one session. Logged when the break ends, is skipped, or the timer stops.
    private var pendingWorkRecord: HubFocusRecord?
    private var breakStartedAt: Date?
    private var pausedBeforeBreak: TimeInterval = 0

    /// True during a break that follows a work round you can still extend.
    var canKeepWorking: Bool { phase.isBreak && pendingWorkRecord != nil }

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
        guard let endsAt else {
            if let first = planDraft?.rounds.first { return TimeInterval(profile(id: first.profileID).workMinutes * 60) }
            return TimeInterval(profile.workMinutes * 60)
        }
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
        applyDailyDefault()
    }

    // MARK: Entry points

    func prepare(title: String, thingsURL: String?) {
        // While a block is being planned, a task fills its next empty round.
        if var plan = planDraft, !isRunning {
            if let index = plan.rounds.firstIndex(where: { $0.title.isEmpty }) {
                plan.rounds[index].title = title
                plan.rounds[index].thingsURL = thingsURL
            } else {
                plan.rounds.append(HubFocusRound(profileID: Self.fittingProfileID(for: 30), title: title, thingsURL: thingsURL))
            }
            planDraft = plan
            return
        }
        draftTitle = title
        draftThingsURL = thingsURL
    }

    // MARK: Planned blocks

    func profile(id: String) -> FocusProfile {
        profiles.first { $0.id == id } ?? (id == "sprint" ? .sprint : .deep)
    }

    /// Work plus its short break, e.g. 50/10 → 60.
    func roundMinutes(_ round: HubFocusRound) -> Int {
        let p = profile(id: round.profileID)
        return p.workMinutes + p.shortBreakMinutes
    }

    func plannedMinutes(_ plan: HubFocusPlan) -> Int {
        plan.rounds.reduce(0) { $0 + roundMinutes($1) }
    }

    private static func fittingProfileID(for minutes: Int) -> String {
        minutes >= 60 ? "deep" : "sprint"
    }

    /// Fill the time with 50/10s, then 25/5s for what's left (at least one round).
    static func autoRounds(for minutes: Int) -> [HubFocusRound] {
        var left = minutes
        var rounds: [HubFocusRound] = []
        while left >= 60 { rounds.append(HubFocusRound(profileID: "deep")); left -= 60 }
        while left >= 30 { rounds.append(HubFocusRound(profileID: "sprint")); left -= 30 }
        if rounds.isEmpty { rounds.append(HubFocusRound(profileID: "sprint")) }
        return rounds
    }

    /// Opens the planner for a calendar event (from now if it has already started).
    func planBlock(for event: HubMeeting) {
        guard !isRunning else { return }
        let from = max(Date(), event.start)
        let minutes = max(0, Int(event.end.timeIntervalSince(from) / 60))
        planDraft = HubFocusPlan(name: event.title, eventID: event.id, start: event.start, end: event.end,
                                 availableMinutes: minutes, rounds: Self.autoRounds(for: minutes))
    }

    /// Opens the planner for a block you size yourself.
    func planBlock(minutes: Int = 120) {
        guard !isRunning else { return }
        planDraft = HubFocusPlan(name: "Focus block", availableMinutes: minutes, rounds: Self.autoRounds(for: minutes))
    }

    func resizeDraft(minutes: Int) {
        guard var plan = planDraft, plan.eventID == nil else { return }
        plan.availableMinutes = minutes
        plan.rounds = Self.autoRounds(for: minutes)
        planDraft = plan
    }

    func addRound(profileID: String) {
        planDraft?.rounds.append(HubFocusRound(profileID: profileID))
    }

    func removeRound(_ id: UUID) {
        planDraft?.rounds.removeAll { $0.id == id }
    }

    func cancelPlan() {
        planDraft = nil
    }

    func startPlan() {
        guard let plan = planDraft, !plan.rounds.isEmpty, !isRunning else { return }
        flushStopReason()
        profileBeforePlan = profile
        activePlan = plan
        planDraft = nil
        roundIndex = 0
        completedInCycle = 0
        startRound()
    }

    private func startRound() {
        guard let plan = activePlan, plan.rounds.indices.contains(roundIndex) else { endPlan(); return }
        let round = plan.rounds[roundIndex]
        profile = profile(id: round.profileID)
        draftTitle = round.title.isEmpty ? plan.name : "\(plan.name) · \(round.title)"
        draftThingsURL = round.thingsURL
        start()
    }

    private func endPlan() {
        activePlan = nil
        roundIndex = 0
        if let previous = profileBeforePlan { profile = previous }
        profileBeforePlan = nil
    }

    /// Called every 30 s with today's events: when a block on the plan calendar begins,
    /// get its rounds ready and ask with a one-click Start.
    func checkPlanEvents(_ events: [HubMeeting], now: Date) {
        let d = UserDefaults.standard
        applyDailyDefault() // runs every 30 s, so a new day flips back to 50/10 while idle
        pingIfEventStarted(events, now: now)
        guard d.object(forKey: Self.planAskKey) as? Bool ?? true, !isRunning, planDraft == nil else { return }
        let calendarName = (d.string(forKey: Self.planCalendarKey) ?? Self.defaultPlanCalendar)
            .trimmingCharacters(in: .whitespaces).lowercased()
        guard !calendarName.isEmpty else { return }
        guard let event = events.first(where: {
            !$0.isAllDay && $0.calendarTitle.lowercased() == calendarName
                && $0.start <= now && now < $0.start.addingTimeInterval(5 * 60)
                && !askedEventIDs.contains($0.id)
        }) else { return }
        askedEventIDs.insert(event.id)
        planBlock(for: event)
        guard let plan = planDraft else { return }
        HubGuardNotifications.shared.postBlock(name: plan.name, summary: Self.summary(of: plan.rounds, timer: self))
    }

    /// A ping when an event starts (plan calendar only, or every timed event), even mid-session,
    /// so you know it's time to start the next block.
    private func pingIfEventStarted(_ events: [HubMeeting], now: Date) {
        let d = UserDefaults.standard
        guard d.object(forKey: Self.pingKey) as? Bool ?? true else { return }
        let all = d.bool(forKey: Self.pingAllKey)
        let calendarName = (d.string(forKey: Self.planCalendarKey) ?? Self.defaultPlanCalendar)
            .trimmingCharacters(in: .whitespaces).lowercased()
        let started = events.filter {
            !$0.isAllDay && $0.start <= now && now < $0.start.addingTimeInterval(60)
                && (all || $0.calendarTitle.lowercased() == calendarName)
                && !pingedEventIDs.contains($0.id)
        }
        guard !started.isEmpty else { return }
        started.forEach { pingedEventIDs.insert($0.id) }
        NSSound(named: NSSound.Name("Ping"))?.play()
    }

    /// "2 × 50/10 + 1 × 25/5"
    static func summary(of rounds: [HubFocusRound], timer: HubFocusTimer) -> String {
        var counts: [(String, Int)] = []
        for round in rounds {
            let label = timer.profile(id: round.profileID).shortLabel.replacingOccurrences(of: " ", with: "")
            if let i = counts.firstIndex(where: { $0.0 == label }) { counts[i].1 += 1 } else { counts.append((label, 1)) }
        }
        return counts.map { "\($0.1) × \($0.0)" }.joined(separator: " + ")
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
        flushPendingWork()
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

    /// During a break: go back to the round that just ended for `minutes` more.
    /// It stays one session (one Notion row, marked Extended); the break time isn't counted.
    func keepWorking(minutes: Int) {
        guard canKeepWorking, let record = pendingWorkRecord else { return }
        pendingWorkRecord = nil
        // The whole break (pauses inside it included) is left out of the session's minutes.
        pausedTotal = pausedBeforeBreak + (breakStartedAt.map { Date().timeIntervalSince($0) } ?? 0)
        breakStartedAt = nil
        completedInCycle = max(0, completedInCycle - 1)
        wasExtended = true
        title = record.title
        begin(.work, seconds: TimeInterval(minutes * 60))
    }

    /// Stopped early: log it, then ask "why?" (optional).
    func stop() {
        guard phase != .idle else { return }
        flushPendingWork()
        if phase == .work, let record = makeRecord(outcome: .stoppedEarly) {
            awaitingStopReason = record
            stopReason = ""
        }
        reset()
        endPlan() // stopping ends the whole block
    }

    func skipBreak() {
        guard phase.isBreak else { return }
        breakFinished()
    }

    /// After a break: the next round of a block starts on its own; otherwise back to idle.
    private func breakFinished() {
        flushPendingWork()
        lastBreakEndedAt = Date()
        reset()
        if let plan = activePlan, roundIndex + 1 < plan.rounds.count {
            roundIndex += 1
            startRound()
        } else {
            endPlan()
        }
    }

    /// Logs the round held during its break (notes typed during the break are kept).
    private func flushPendingWork() {
        guard var record = pendingWorkRecord else { return }
        pendingWorkRecord = nil
        breakStartedAt = nil
        let typed = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        if !typed.isEmpty { record.notes = typed }
        finish(record)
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
            let record = makeRecord(outcome: wasExtended ? .extended : .completed)
            completedInCycle += 1
            if activePlan != nil {
                // Blocks use each round's short break. After the last round the break still runs
                // (so Work +5 / +10 are offered), then the block ends in breakFinished().
                holdDuringBreak(record)
                begin(.shortBreak, seconds: TimeInterval(profile.shortBreakMinutes * 60))
                return
            }
            holdDuringBreak(record)
            let long = completedInCycle % max(1, profile.longBreakAfter) == 0
            begin(long ? .longBreak : .shortBreak,
                  seconds: TimeInterval((long ? profile.longBreakMinutes : profile.shortBreakMinutes) * 60))
        } else {
            breakFinished()
        }
    }

    private func holdDuringBreak(_ record: HubFocusRecord?) {
        pendingWorkRecord = record
        breakStartedAt = Date()
        pausedBeforeBreak = pausedTotal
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
