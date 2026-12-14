//
//  HubGuardViews.swift
//  boringNotch
//
//  NotchHub: Focus Guard nudge, menu-bar items and settings for Guard & Privacy (brief 6.5, 6.6).
//

import KeyboardShortcuts
import SwiftUI

/// Shown at the top of the Home Focus pane while Focus Guard is nudging.
struct HubNudgeBanner: View {
    @ObservedObject var guardian = HubFocusGuard.shared

    var body: some View {
        if guardian.isNudging {
            VStack(alignment: .leading, spacing: 6) {
                Text("\(Int(guardian.uncoveredSeconds / 60)) min without a focus session")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color(hubHex: 0xFF9F0A))
                HStack(spacing: 5) {
                    HubPill(label: "25/5") { guardian.startFocus(.sprint) }
                    HubPill(label: "50/10") { guardian.startFocus(.deep) }
                    HubPill(label: "Not now") { guardian.notNow() }
                }
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 10).fill(HubTheme.surface1))
        }
    }
}

/// Items at the top of the menu-bar menu.
struct HubMenuItems: View {
    @ObservedObject var quiet = HubQuiet.shared
    @ObservedObject var guardian = HubFocusGuard.shared

    var body: some View {
        if quiet.isActive {
            Button("End Quiet (\(quiet.minutesLeft) min left)") { quiet.end() }
        } else {
            Button("Quiet 1h") { quiet.start() }
        }
        if let until = guardian.pausedUntil, until > Date() {
            Button("Resume Focus Guard (paused until \(until.formatted(date: .omitted, time: .shortened)))") {
                guardian.resume()
            }
        } else {
            Button("Pause Focus Guard 1h") { guardian.pause(hours: 1) }
            Button("Pause Focus Guard until tomorrow") { guardian.pauseUntilTomorrow() }
        }
    }
}

struct HubPrivacySettingsSection: View {
    @AppStorage(HubFocusGuard.enabledKey) private var guardEnabled = true
    @AppStorage(HubFocusGuard.thresholdKey) private var threshold = 5
    @AppStorage(HubFocusGuard.stealthKey) private var stealth = true
    @AppStorage(HubFocusGuard.meetingModeKey) private var meetingMode = true
    @AppStorage(HubQuiet.useOffShortcutKey) private var useOffShortcut = false
    @AppStorage(HubQuiet.useShortcutKey) private var useShortcut = false

    var body: some View {
        Section {
            Toggle("Focus Guard", isOn: $guardEnabled)
            if guardEnabled {
                Stepper("Nudge after \(threshold) min without a session", value: $threshold, in: 2...30)
            }
            Toggle("Stealth: closed notch shows no song, task or meeting names", isOn: $stealth)
                .onChange(of: stealth) { HubLiveState.shared.recompute() }
            Toggle("Meeting mode: notch goes black during calls", isOn: $meetingMode)
            KeyboardShortcuts.Recorder("Quiet 1h", name: .hubQuietToggle)
            Toggle("Quiet also runs the Shortcut “\(HubQuiet.onShortcut)” (e.g. to turn on Do Not Disturb)", isOn: $useShortcut)
            Toggle("Ending Quiet early runs the Shortcut “\(HubQuiet.offShortcut)”", isOn: $useOffShortcut)
                .disabled(!useShortcut)
        } header: {
            Text("Guard & Privacy")
        } footer: {
            Text("Meeting mode turns on for calendar events with other people, or when the camera is on. Quiet 1h hides the notch and pauses Notch Hub's own nudges for an hour; it doesn't change your Focus unless you turn on the Shortcut option above. No app can fully hide itself from screen sharing: share a window, not the whole screen.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
