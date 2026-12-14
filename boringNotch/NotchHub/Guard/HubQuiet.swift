//
//  HubQuiet.swift
//  boringNotch
//
//  NotchHub: Quiet 1h (brief 6.6 layer 3). Hides the notch and pauses Focus Guard nudges.
//  It leaves macOS Focus alone unless you opt in to running your Shortcut "Notch Quiet"
//  (apps can't mute other apps' notifications or toggle Focus directly).
//  Ending early runs "Notch Quiet Off" if you made one and opted in.
//

import AppKit
import Foundation

@MainActor
final class HubQuiet: ObservableObject {
    static let shared = HubQuiet()

    static let onShortcut = "Notch Quiet"
    static let offShortcut = "Notch Quiet Off"
    static let useOffShortcutKey = "hub.quiet.useOffShortcut"
    static let useShortcutKey = "hub.quiet.useShortcut"
    static var usesShortcut: Bool { UserDefaults.standard.bool(forKey: useShortcutKey) }

    @Published private(set) var endsAt: Date?
    @Published private(set) var now = Date()

    private var timer: Task<Void, Never>?

    var isActive: Bool {
        guard let endsAt else { return false }
        return endsAt > now
    }

    var minutesLeft: Int {
        guard let endsAt else { return 0 }
        return max(0, Int((endsAt.timeIntervalSince(now) / 60).rounded(.up)))
    }

    func toggle() {
        isActive ? end() : start()
    }

    func start(hours: Double = 1) {
        now = Date()
        endsAt = now.addingTimeInterval(hours * 3600)
        if Self.usesShortcut { Self.runShortcut(Self.onShortcut) }
        HubLiveState.shared.recompute()
        timer?.cancel()
        timer = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(20))
                guard let self else { return }
                self.now = Date()
                if !self.isActive {
                    self.finish(runOffShortcut: false)
                    return
                }
            }
        }
    }

    func end() {
        finish(runOffShortcut: true)
    }

    private func finish(runOffShortcut: Bool) {
        timer?.cancel()
        timer = nil
        endsAt = nil
        now = Date()
        if runOffShortcut && Self.usesShortcut && UserDefaults.standard.bool(forKey: Self.useOffShortcutKey) { Self.runShortcut(Self.offShortcut) }
        HubLiveState.shared.recompute()
    }

    /// Tries the `shortcuts` command line first (silent); falls back to the shortcuts:// URL.
    private static func runShortcut(_ name: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
        process.arguments = ["run", name]
        process.terminationHandler = { finished in
            guard finished.terminationStatus != 0 else { return }
            openShortcutURL(name)
        }
        do {
            try process.run()
        } catch {
            openShortcutURL(name)
        }
    }

    nonisolated private static func openShortcutURL(_ name: String) {
        var components = URLComponents()
        components.scheme = "shortcuts"
        components.host = "run-shortcut"
        components.queryItems = [URLQueryItem(name: "name", value: name)]
        if let url = components.url {
            DispatchQueue.main.async { NSWorkspace.shared.open(url) }
        }
    }
}
