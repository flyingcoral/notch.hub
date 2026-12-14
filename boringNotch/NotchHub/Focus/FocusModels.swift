//
//  FocusModels.swift
//  boringNotch
//
//  NotchHub: pomodoro profiles and categories (brief section 6.3).
//

import Foundation
import SwiftUI

struct FocusProfile: Identifiable, Hashable, Codable {
    let id: String
    var name: String
    var workMinutes: Int
    var shortBreakMinutes: Int
    var longBreakMinutes: Int
    var longBreakAfter: Int

    /// e.g. "50 / 10"
    var shortLabel: String { "\(workMinutes) / \(shortBreakMinutes)" }

    static let sprint = FocusProfile(id: "sprint", name: "Sprint", workMinutes: 25, shortBreakMinutes: 5, longBreakMinutes: 15, longBreakAfter: 4)
    static let deep = FocusProfile(id: "deep", name: "Deep", workMinutes: 50, shortBreakMinutes: 10, longBreakMinutes: 20, longBreakAfter: 2)
    static let defaults: [FocusProfile] = [.sprint, .deep]
}

struct FocusCategory: Identifiable, Hashable, Codable {
    let id: String
    var name: String
    var colorHex: UInt32

    var color: Color { Color(hubHex: colorHex) }

    static let defaults: [FocusCategory] = [
        FocusCategory(id: "deep-work", name: "Deep Work", colorHex: 0xFF9F0A),
        FocusCategory(id: "prep", name: "Prep", colorHex: 0x64D2FF),
        FocusCategory(id: "admin", name: "Admin", colorHex: 0xBF5AF2),
        FocusCategory(id: "learning", name: "Learning", colorHex: 0x30D158),
        FocusCategory(id: "personal", name: "Personal", colorHex: 0xFF375F),
    ]
}

enum FocusFormat {
    /// 3000 -> "50:00", 61 -> "01:01". Negative values clamp to zero.
    static func clock(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.up)))
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}

/// One round of a planned focus block: a work session plus its short break.
struct HubFocusRound: Identifiable, Hashable, Codable {
    var id = UUID()
    var profileID: String
    var title = ""
    var thingsURL: String?
}

/// A block of focus time (often a calendar event) split into rounds that run back to back.
struct HubFocusPlan: Hashable {
    var name: String
    var eventID: String?
    var start: Date?
    var end: Date?
    var availableMinutes: Int
    var rounds: [HubFocusRound]
}
