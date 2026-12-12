//
//  HubTabSwipe.swift
//  boringNotch
//
//  NotchHub: two-finger horizontal swipe on the trackpad moves between tabs while the
//  notch is open, one tab per swipe, in the tab bar's order. Swipes that start over a
//  horizontally scrollable list (playlists, category pills) are left to that list.
//

import AppKit
import SwiftUI

enum HubTabs {
    /// The tab bar's order (components/Tabs/TabSelectionView.swift).
    static var order: [NotchViews] { tabs.map(\.view) }

    static func step(from current: NotchViews, by offset: Int) -> NotchViews? {
        let order = order
        guard let index = order.firstIndex(of: current) else { return nil }
        let next = index + offset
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
        }

        func remove() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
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
            // Fingers left → next tab (like turning a page), fingers right → previous.
            if let target = HubTabs.step(from: coordinator.currentView, by: accumulated < 0 ? 1 : -1) {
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
