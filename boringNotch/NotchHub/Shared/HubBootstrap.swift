//
//  HubBootstrap.swift
//  boringNotch
//
//  NotchHub: one call at launch to start our modules and global shortcuts.
//

import Foundation
import KeyboardShortcuts

extension KeyboardShortcuts.Name {
    /// ⌥⌘F: start / pause focus (brief section 5).
    static let hubFocusToggle = Self("hubFocusToggle", default: .init(.f, modifiers: [.option, .command]))
    /// ⌥⌘H: Quiet 1h on / off.
    static let hubQuietToggle = Self("hubQuietToggle", default: .init(.h, modifiers: [.option, .command]))
    /// ⌥⌘V: open Clipboard history (handled in AppDelegate, which owns the notch view models).
    static let hubClipboard = Self("hubClipboard", default: .init(.v, modifiers: [.option, .command]))
}

@MainActor
enum HubBootstrap {
    private static var started = false

    static func start() {
        guard !started else { return }
        started = true

        KeyboardShortcuts.onKeyDown(for: .hubFocusToggle) {
            Task { @MainActor in HubFocusTimer.shared.startOrTogglePause() }
        }

        KeyboardShortcuts.onKeyDown(for: .hubQuietToggle) {
            Task { @MainActor in HubQuiet.shared.toggle() }
        }

        _ = HubLiveState.shared
        HubFocusGuard.shared.start()
        HubClipboard.shared.start()
        _ = HubSpotify.shared
        HubMeetings.shared.start()
        HubClaude.shared.start()
        Task { await HubNotion.shared.flush() }
    }
}
