//
//  HubTabSwipe.swift
//  boringNotch
//
//  NotchHub: Tab / Shift+Tab move between tabs (wrapping), and 1…9 jump to that tab, while
//  the notch has the keyboard. A two-finger sideways swipe no longer switches tabs
//  (2026-12-31): over the month calendar it moves one month per swipe, in the direction set by
//  the Mac's scrolling setting, elsewhere it does nothing. Swipes that start over a horizontally scrollable list
//  (playlists, category pills) are left to that list.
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

private struct HubTabSwipeMonitor: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        context.coordinator.install(on: view)
        return view
    }
    func updateNSView(_ nsView: NSView, context: Context) {}
    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) { coordinator.remove() }
    func makeCoordinator() -> Coordinator { Coordinator() }

    @MainActor final class Coordinator {
        /// Points of finger travel needed to change tab.
        private let threshold: CGFloat = 70
        private var monitor: Any?
        private var keyMonitor: Any?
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
            // Tab / Shift+Tab move between tabs while the notch has the keyboard.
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
            monitor = nil
            keyMonitor = nil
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
            // Only the month calendar takes sideways swipes. It follows the Mac's scroll direction
            // setting, like scrolling a wide page: scrolling towards the right shows the next month.
            // Natural scrolling: fingers left → next. Natural scrolling off: fingers right → next.
            if HubMonthSwipeArea.contains(event, in: window) {
                let content = event.isDirectionInvertedFromDevice ? accumulated : -accumulated
                HubMeetings.shared.showMonth(by: content < 0 ? 1 : -1)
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
