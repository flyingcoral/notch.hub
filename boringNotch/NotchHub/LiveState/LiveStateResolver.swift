//
//  LiveStateResolver.swift
//  boringNotch
//
//  NotchHub: decides what the CLOSED notch shows (brief section 5).
//  Priority: meeting mode (stays black) > running focus timer > meeting within 10 min > music > nothing.
//  Pure logic so it can be unit tested; wiring into the closed notch comes later in M1.
//

import Foundation

enum ClosedNotchLiveState: Equatable {
    case focus(remaining: TimeInterval, colorHex: UInt32)
    case meetingSoon(minutes: Int)
    case music
    case idle
}

struct LiveStateInputs: Equatable {
    var meetingModeActive: Bool = false
    var focusRemaining: TimeInterval? = nil
    var focusColorHex: UInt32 = 0xFF9F0A
    var minutesToNextMeeting: Int? = nil
    var isMusicPlaying: Bool = false
}

enum LiveStateResolver {
    static let meetingHeadsUpMinutes = 10

    static func resolve(_ input: LiveStateInputs) -> ClosedNotchLiveState {
        if input.meetingModeActive {
            return .idle
        }
        if let remaining = input.focusRemaining, remaining > 0 {
            return .focus(remaining: remaining, colorHex: input.focusColorHex)
        }
        if let minutes = input.minutesToNextMeeting, minutes >= 0, minutes <= meetingHeadsUpMinutes {
            return .meetingSoon(minutes: minutes)
        }
        if input.isMusicPlaying {
            return .music
        }
        return .idle
    }
}
