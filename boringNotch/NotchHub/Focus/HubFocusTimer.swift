//
//  HubFocusTimer.swift
//  boringNotch
//
//  NotchHub: pomodoro engine (brief 6.3). M3 adds the "prepare from a Things task" entry point;
//  M4 fills in the timer, end states and the Notion log.
//

import Foundation

@MainActor
final class HubFocusTimer: ObservableObject {
    static let shared = HubFocusTimer()

    /// Title and Things link for the next session, prefilled by "▶ Focus" on a task.
    @Published var draftTitle = ""
    @Published var draftThingsURL: String?

    func prepare(title: String, thingsURL: String?) {
        draftTitle = title
        draftThingsURL = thingsURL
    }
}
