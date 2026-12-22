//
//  HubTabSwipe.swift
//  boringNotch
//
//  NotchHub: two-finger horizontal swipe on the trackpad moves between tabs while the
//  notch is open, one tab per swipe, in the tab bar's order (fingers right → next).
//  Tab / Shift+Tab do the same (wrapping), and 1…9 jump to that tab, while the notch has
//  the keyboard. Swipes that start over a
//  horizontally scrollable list (playlists, category pills) are left to that list.
//

import AppKit
import SwiftUI

enum HubTabs {
    /// The tab bar's order (components/Tabs/TabSelectionView.swift).
    static var order: [NotchViews] { tabs.map(\.view) }

    static func step(from current: NotchViews, by offset: Int, wrap: Bool = false) -> NotchViews? {
        let order = order
        guard let index = order.firstIndex(of: current), !order.isEmpty else { return nil }
        var next = index + offset
        if wrap { next = (next % order.count + order.count) % order.count }
        guard order.indices.contains(next) else { return nil }
        return order[next]
    }

    @MainActor static func open(_ view: NotchViews) {
        withAnimation(.smooth) { BoringViewCoordinator.shared.currentView = view }
    }
}

extension View {
    func hubTabSwipe() -> some View {
        background(HubTabSwipeMonitor())
    }
}

/// When on, the open notch takes the keyboard as soon as it opens, so Tab / Shift+Tab and the
/// number keys work without clicking inside first. It hands the keyboard back when the notch closes.
let hubKeysOnOpenKey = "hub.keys.onOpen"

private var hubKeysOnOpen: Bool { UserDefaults.standard.object(forKey: hubKeysOnOpenKey) as? Bool ?? true }

/// Takes the keyboard when it appears in the open notch (see hubKeysOnOpenKey).
/// The panel is non-activating, so this gives it the keys without switching apps.
private final class HubKeyGrabView: NSView {
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil, hubKeysOnOpen else { return }
        // Once now, and again after the open animation in case the panel wasn't ready.
        for delay in [0.0, 0.25] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, let window = self.window, window.isVisible, !window.isKeyWindow else { return }
                window.makeKey()
            }
        }
    }
}

private struct HubTabSwipeMonitor: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = HubKeyGrabView()
        context.coordinator.install(on: view)
        return view
    }
    func updateNSView(_ nsView: NSView, context: Context) {}
    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        coordinator.remove()
        HubKeyboard.releaseFocus() // notch closed: keys go back to the app you were in
    }
    func makeCoordinator() -> Coordinator { Coordinator() }

    @MainActor final class Coordinator {
        /// Points of finger travel needed to change tab.
        private let threshold: CGFloat = 70
        private var monitor: Any?
        private var keyMonitor: Any?
        private var clickMonitor: Any?
        private var accumulated: CGFloat = 0
        private var firedThisGesture = false
        private var ignoringThisGesture = false

        func install(on view: NSView) {
            remove()
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel]) { [weak self, weak view] event in
                guard let self, let view, let window = view.window, event.window === window else { return event }
                self.handle(event, in: window)
                return event
            }
            // A click anywhere in the open notch, even on empty space, takes the keyboard back
            // (the panel otherwise only becomes key for text fields).
            clickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown]) { [weak view] event in
                guard hubKeysOnOpen, let view, let window = view.window, event.window === window,
                      !window.isKeyWindow else { return event }
                window.makeKey()
                return event
            }
            // Tab / Shift+Tab move between tabs while the notch has the keyboard (it takes it on open).
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak view] event in
                guard let view, let window = view.window, event.window === window else { return event }
                let mods = event.modifierFlags.intersection([.command, .option, .control])
                guard mods.isEmpty else { return event }

                // 1…9 jump straight to that tab, unless you're typing in a field.
                if let digit = event.charactersIgnoringModifiers.flatMap({ Int($0) }), (1...9).contains(digit),
                   !(window.firstResponder is NSTextView) {
                    let order = HubTabs.order
                    guard digit <= order.count else { return nil }
                    HubTabs.open(order[digit - 1])
                    return nil
                }

                guard event.keyCode == 48 else { return event } // Tab
                // A multi-line text area (focus notes) keeps Tab for itself.
                if let editor = window.firstResponder as? NSTextView, !editor.isFieldEditor { return event }
                let back = event.modifierFlags.contains(.shift)
                let coordinator = BoringViewCoordinator.shared
                guard let target = HubTabs.step(from: coordinator.currentView, by: back ? -1 : 1, wrap: true) else { return event }
                window.makeFirstResponder(nil)
                HubTabs.open(target)
                return nil
            }
        }

        func remove() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
            if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
            monitor = nil
            keyMonitor = nil
            clickMonitor = nil
        }

        private func handle(_ event: NSEvent, in window: NSWindow) {
            // Trackpad gestures only; momentum after lift-off doesn't count.
            guard event.hasPreciseScrollingDeltas, event.momentumPhase == [] else { return }

            if event.phase.contains(.began) || event.phase.contains(.mayBegin) {
                accumulated = 0
                firedThisGesture = false
                ignoringThisGesture = Self.startsOverHorizontalList(event, in: window)
            }
            if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
                accumulated = 0
                return
            }
            guard !firedThisGesture, !ignoringThisGesture else { return }

            let dx = event.scrollingDeltaX
            let dy = event.scrollingDeltaY
            guard abs(dx) >= 1.5 * abs(dy) else { return }

            // Finger movement, whatever the natural-scrolling setting: negative = fingers move left.
            let finger = event.isDirectionInvertedFromDevice ? dx : -dx
            accumulated += finger
            guard abs(accumulated) >= threshold else { return }

            firedThisGesture = true
            let coordinator = BoringViewCoordinator.shared
            // Fingers right → next tab, fingers left → previous (the tab bar slides with your fingers).
            if let target = HubTabs.step(from: coordinator.currentView, by: accumulated > 0 ? 1 : -1) {
                HubTabs.open(target)
            }
        }

        private static func startsOverHorizontalList(_ event: NSEvent, in window: NSWindow) -> Bool {
            guard let content = window.contentView else { return false }
            var view = content.hitTest(content.convert(event.locationInWindow, from: nil))
            while let current = view {
                if let scroll = current as? NSScrollView,
                   let document = scroll.documentView,
                   document.frame.width > scroll.contentSize.width + 1 {
                    return true
                }
                view = current.superview
            }
            return false
        }
    }
}
