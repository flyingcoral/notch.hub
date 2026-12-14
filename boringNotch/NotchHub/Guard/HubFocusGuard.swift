//
//  HubFocusGuard.swift
//  boringNotch
//
//  NotchHub: Focus Guard (brief 6.5). After 5 min of active use with no pomodoro and no
//  meeting: (1) the closed notch nudges and Home offers 25/5 · 50/10 · Not now;
//  (2) at 15 min, one macOS notification with the same buttons; (3) then silent until
//  the next activity block. Also owns Meeting mode detection (brief 6.6 layer 2).
//

import AppKit
import Foundation
import UserNotifications

@MainActor
final class HubFocusGuard: ObservableObject {
    static let shared = HubFocusGuard()

    static let enabledKey = "hub.guard.enabled"
    static let thresholdKey = "hub.guard.thresholdMinutes"
    static let meetingModeKey = "hub.privacy.meetingMode"
    static let stealthKey = "hub.privacy.stealth"

    private static let tick: TimeInterval = 15
    private static let notificationAfter: TimeInterval = 15 * 60
    /// An idle gap this long ends an "activity block".
    private static let blockGap: TimeInterval = 5 * 60
    private static let breakGrace: TimeInterval = 5 * 60

    @Published private(set) var isNudging = false
    @Published private(set) var uncoveredSeconds: TimeInterval = 0
    @Published private(set) var pausedUntil: Date?
    @Published private(set) var inMeeting = false

    private var snoozedUntil: Date?
    private var notifiedThisBlock = false
    private var silentUntilNextBlock = false
    private var loop: Task<Void, Never>?

    var enabled: Bool { UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true }
    var thresholdSeconds: TimeInterval {
        let minutes = UserDefaults.standard.integer(forKey: Self.thresholdKey)
        return TimeInterval((minutes > 0 ? minutes : 5) * 60)
    }
    var meetingModeEnabled: Bool { UserDefaults.standard.object(forKey: Self.meetingModeKey) as? Bool ?? true }
    static var stealthEnabled: Bool { UserDefaults.standard.object(forKey: stealthKey) as? Bool ?? true }

    var isPaused: Bool {
        if let pausedUntil, pausedUntil > Date() { return true }
        return HubQuiet.shared.isActive
    }

    private init() {}

    func start() {
        guard loop == nil else { return }
        HubGuardNotifications.shared.register()
        loop = Task { [weak self] in
            while !Task.isCancelled {
                self?.evaluate()
                try? await Task.sleep(for: .seconds(Self.tick))
            }
        }
    }

    // MARK: Controls

    func notNow() {
        snoozedUntil = Date().addingTimeInterval(15 * 60)
        clearNudge()
    }

    func pause(hours: Double) {
        pausedUntil = Date().addingTimeInterval(hours * 3600)
        clearNudge()
    }

    func pauseUntilTomorrow() {
        let tomorrow = Calendar.current.startOfDay(for: Date().addingTimeInterval(86400))
        pausedUntil = Calendar.current.date(byAdding: .hour, value: 6, to: tomorrow)
        clearNudge()
    }

    func resume() {
        pausedUntil = nil
    }

    /// Start from a nudge: prefills the category from the last session (timer remembers it).
    func startFocus(_ profile: FocusProfile) {
        let timer = HubFocusTimer.shared
        timer.profile = profile
        timer.start()
        clearNudge()
    }

    // MARK: Engine

    private func evaluate() {
        let presence = HubPresence.shared
        let now = Date()

        // Meeting detection: a calendar event with others, or the camera on.
        // (Mic use isn't counted: dictation and note-taking apps keep it open.)
        let meeting = HubMeetings.shared.inMeetingWithOthers || presence.cameraInUse
        if meeting != inMeeting { inMeeting = meeting }
        let meetingMode = meetingModeEnabled && meeting
        if HubLiveState.shared.meetingModeActive != meetingMode {
            HubLiveState.shared.meetingModeActive = meetingMode
        }

        if let pausedUntil, pausedUntil <= now { self.pausedUntil = nil }

        guard enabled, !isPaused, !meeting, !isCovered(now) else {
            reset(keepBlock: true)
            return
        }

        if presence.idleSeconds >= Self.blockGap || presence.screenLocked || presence.screenAsleep {
            // A new activity block starts after a real break from the keyboard.
            reset(keepBlock: false)
            return
        }
        guard presence.isActive else { return }

        uncoveredSeconds += Self.tick
        if let snoozedUntil, snoozedUntil > now { return }
        if silentUntilNextBlock { return }

        if uncoveredSeconds >= thresholdSeconds && !isNudging {
            isNudging = true
            HubLiveState.shared.recompute()
        }
        if uncoveredSeconds >= Self.notificationAfter && !notifiedThisBlock {
            notifiedThisBlock = true
            silentUntilNextBlock = true
            HubGuardNotifications.shared.post(minutes: Int(uncoveredSeconds / 60))
            clearNudge()
        }
    }

    private func isCovered(_ now: Date) -> Bool {
        let timer = HubFocusTimer.shared
        if timer.isRunning { return true }
        if let ended = timer.lastBreakEndedAt, now.timeIntervalSince(ended) < Self.breakGrace { return true }
        return false
    }

    private func reset(keepBlock: Bool) {
        uncoveredSeconds = 0
        clearNudge()
        if !keepBlock {
            notifiedThisBlock = false
            silentUntilNextBlock = false
            snoozedUntil = nil
        }
    }

    private func clearNudge() {
        if isNudging {
            isNudging = false
            HubLiveState.shared.recompute()
        }
    }
}

/// The one macOS notification at 15 min, with 25/5 · 50/10 · Not now buttons.
final class HubGuardNotifications: NSObject, UNUserNotificationCenterDelegate {
    static let shared = HubGuardNotifications()
    private static let category = "HUB_FOCUS_GUARD"
    private static let blockCategory = "HUB_FOCUS_BLOCK"

    func register() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        let sprint = UNNotificationAction(identifier: "sprint", title: "25/5", options: [])
        let deep = UNNotificationAction(identifier: "deep", title: "50/10", options: [])
        let later = UNNotificationAction(identifier: "later", title: "Not now (15 min)", options: [])
        center.setNotificationCategories([
            UNNotificationCategory(identifier: Self.category, actions: [sprint, deep, later], intentIdentifiers: [], options: []),
            UNNotificationCategory(identifier: Self.blockCategory, actions: [
                UNNotificationAction(identifier: "block.start", title: "Start", options: []),
                UNNotificationAction(identifier: "block.later", title: "Not now", options: []),
            ], intentIdentifiers: [], options: []),
        ])
    }

    func post(minutes: Int) {
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = "\(minutes) min without a focus session"
            content.body = "Start one, or snooze for 15 minutes."
            content.categoryIdentifier = Self.category
            let request = UNNotificationRequest(identifier: "hub.guard", content: content, trigger: nil)
            center.add(request)
        }
    }

    /// A block on the plan calendar just began: one-click Start with the suggested rounds.
    func postBlock(name: String, summary: String) {
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = "\(name) is starting"
            content.body = "Start \(summary)? Or open the notch's Focus tab to change the rounds."
            content.categoryIdentifier = Self.blockCategory
            let request = UNNotificationRequest(identifier: "hub.block", content: content, trigger: nil)
            center.add(request)
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let action = response.actionIdentifier
        Task { @MainActor in
            let guardian = HubFocusGuard.shared
            switch action {
            case "sprint": guardian.startFocus(.sprint)
            case "deep": guardian.startFocus(.deep)
            case "later": guardian.notNow()
            case "block.start": HubFocusTimer.shared.startPlan()
            case "block.later": HubFocusTimer.shared.cancelPlan()
            case UNNotificationDefaultActionIdentifier:
                if response.notification.request.content.categoryIdentifier == Self.blockCategory {
                    BoringViewCoordinator.shared.currentView = .focus
                }
            default: break
            }
        }
        completionHandler()
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
}
