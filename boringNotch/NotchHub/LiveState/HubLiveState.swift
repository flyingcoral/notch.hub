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
        case focus
        case meetingSoon
    }

    /// What our closed-notch activity shows; `.none` lets upstream (music, face) take over.
    @Published private(set) var kind: Kind = .none

    /// Set by later milestones: M5 (minutes to next meeting), M6 (meeting mode).
    @Published var minutesToNextMeeting: Int?
    @Published var meetingModeActive = false

    private var cancellables: Set<AnyCancellable> = []

    private init() {
        let timer = HubFocusTimer.shared
        timer.$phase.map { _ in () }
            .merge(with: $minutesToNextMeeting.map { _ in () }, $meetingModeActive.map { _ in () })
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
        let next: Kind
        switch LiveStateResolver.resolve(input) {
        case .focus: next = .focus
        case .meetingSoon: next = .meetingSoon
        case .music, .idle: next = .none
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
                case .meetingSoon:
                    Image(systemName: "video.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(HubTheme.meeting)
                        .opacity(pulse && (live.minutesToNextMeeting ?? 99) <= 5 ? 0.35 : 1)
                        .animation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true), value: pulse)
                        .onAppear { pulse = true }
                        .onDisappear { pulse = false }
                case .none:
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
                case .none:
                    EmptyView()
                }
            }
            .frame(minWidth: 60, alignment: .center)
        }
        .frame(height: height, alignment: .center)
    }
}
