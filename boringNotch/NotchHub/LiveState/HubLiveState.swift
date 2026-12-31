//
//  HubLiveState.swift
//  boringNotch
//
//  NotchHub: feeds LiveStateResolver from the modules and renders our closed-notch activity.
//  Only publishes when *what* the closed notch shows changes (not every second), so the big
//  upstream ContentView doesn't re-render on each timer tick.
//

import Combine
import SwiftUI

@MainActor
final class HubLiveState: ObservableObject {
    static let shared = HubLiveState()

    enum Kind: Equatable {
        case none
        /// Meeting mode or Quiet: closed notch fully black, no hover-open.
        case blackout
        case focus
        case meetingSoon
        /// Focus Guard nudge.
        case nudge
        /// Stealth: music playing, shown without album art.
        case stealthMusic
        /// Unseen Claude notifications or an approval waiting (not during a focus block).
        case claude
    }

    /// What our closed-notch activity shows; `.none` lets upstream (music, face) take over.
    @Published private(set) var kind: Kind = .none

    /// Set by later milestones: M5 (minutes to next meeting), M6 (meeting mode).
    @Published var minutesToNextMeeting: Int?
    @Published var meetingModeActive = false

    private var cancellables: Set<AnyCancellable> = []

    /// Hover doesn't open the notch in Meeting mode or Quiet (the hotkey still does).
    var blocksHoverOpen: Bool { kind == .blackout }

    private init() {
        let timer = HubFocusTimer.shared
        timer.$phase.map { _ in () }
            .merge(with: $minutesToNextMeeting.map { _ in () }, $meetingModeActive.map { _ in () })
            .merge(with: MusicManager.shared.$isPlaying.removeDuplicates().map { _ in () })
            .receive(on: RunLoop.main)
            .sink { [weak self] in self?.recompute() }
            .store(in: &cancellables)
    }

    func recompute() {
        let timer = HubFocusTimer.shared
        let input = LiveStateInputs(
            meetingModeActive: meetingModeActive,
            focusRemaining: timer.isRunning ? max(1, timer.remaining) : nil,
            focusColorHex: timer.category.colorHex,
            minutesToNextMeeting: minutesToNextMeeting,
            isMusicPlaying: false
        )
        var next: Kind
        switch LiveStateResolver.resolve(input) {
        case .focus: next = .focus
        case .meetingSoon: next = .meetingSoon
        case .music, .idle: next = .none
        }
        if meetingModeActive || HubQuiet.shared.isActive {
            next = .blackout
        } else if next == .none && HubFocusGuard.shared.isNudging {
            next = .nudge
        } else if next == .none && (HubClaude.shared.waitingApproval || HubClaude.shared.loudCount > 0) {
            next = .claude
        } else if next == .none && HubFocusGuard.stealthEnabled && MusicManager.shared.isPlaying {
            next = .stealthMusic
        }
        if next != kind { kind = next }
    }
}

/// Closed notch: category dot on the left, countdown on the right (Stealth: no titles).
struct HubClosedLiveView: View {
    let notchWidth: CGFloat
    let height: CGFloat
    @ObservedObject var timer = HubFocusTimer.shared
    @ObservedObject var live = HubLiveState.shared
    @ObservedObject var claude = HubClaude.shared
    /// T-5 heads-up: the camera icon pulses.
    @State private var pulse = false

    var body: some View {
        HStack(spacing: 0) {
            HStack {
                switch live.kind {
                case .focus:
                    Circle()
                        .fill(timer.phase.isBreak ? HubTheme.textTertiary : timer.category.color)
                        .frame(width: 8, height: 8)
                        .opacity(timer.isPaused ? 0.4 : 1)
                    hubClaudeBadge // NotchHub: quiet Claude count during focus
                case .meetingSoon:
                    Image(systemName: "video.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(HubTheme.meeting)
                        .opacity(pulse && (live.minutesToNextMeeting ?? 99) <= 5 ? 0.35 : 1)
                        .animation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true), value: pulse)
                        .onAppear { pulse = true }
                        .onDisappear { pulse = false }
                case .nudge:
                    Image(systemName: "timer")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color(hubHex: 0xFF9F0A))
                case .stealthMusic:
                    Image(systemName: "music.note")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(HubTheme.textTertiary)
                case .claude:
                    Image(systemName: "sparkle")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(claude.waitingApproval ? Color(hubHex: 0xFF9F0A) : HubTheme.textPrimary)
                case .none, .blackout:
                    EmptyView()
                }
            }
            .frame(minWidth: 60, alignment: .center)

            Rectangle()
                .fill(.black)
                .frame(width: notchWidth - 20)

            HStack {
                switch live.kind {
                case .focus:
                    Text(FocusFormat.clock(timer.remaining))
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(timer.phase.isBreak ? HubTheme.textSecondary : timer.category.color)
                        .opacity(timer.isPaused ? 0.5 : 1)
                case .meetingSoon:
                    Text("Meet in \(live.minutesToNextMeeting ?? 0)m")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(HubTheme.meeting)
                        .lineLimit(1)
                        .fixedSize()
                case .nudge:
                    Text("Focus?")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color(hubHex: 0xFF9F0A))
                        .fixedSize()
                case .stealthMusic:
                    AudioSpectrumView(isPlaying: .constant(true))
                        .frame(width: 16, height: 12)
                case .claude:
                    Text(claude.waitingApproval ? "Approve?" : "\(claude.loudCount) new")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(claude.waitingApproval ? Color(hubHex: 0xFF9F0A) : HubTheme.textSecondary)
                        .lineLimit(1)
                        .fixedSize()
                case .none, .blackout:
                    EmptyView()
                }
            }
            .frame(minWidth: 60, alignment: .center)
        }
        .frame(height: height, alignment: .center)
    }

    /// Small Claude count next to the focus dot: dim when held back, orange when a let-through project wants you.
    @ViewBuilder
    private var hubClaudeBadge: some View {
        let total = claude.loudCount + claude.quietCount
        if total > 0 {
            HStack(spacing: 2) {
                Image(systemName: "sparkle").font(.system(size: 8, weight: .bold))
                Text("\(total)").font(.system(size: 10, weight: .semibold, design: .rounded)).monospacedDigit()
            }
            .foregroundStyle(claude.loudCount > 0 || claude.waitingApproval ? Color(hubHex: 0xFF9F0A) : HubTheme.textTertiary)
        }
    }
}
