//
//  HubComponents.swift
//  boringNotch
//
//  NotchHub: small reusable pieces shared by all panes.
//

import SwiftUI

/// Rounded pill used for profiles, tags, categories and playlists.
struct HubPill: View {
    let label: String
    var selected: Bool = false
    var dotColor: Color? = nil
    var selectedFill: Color = .white
    var action: () -> Void = {}

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let dotColor {
                    Circle().fill(dotColor).frame(width: 7, height: 7)
                }
                Text(label)
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
            }
            .padding(.horizontal, 9)
            .frame(height: 22)
            .foregroundStyle(selected && dotColor == nil ? Color.black : HubTheme.textSecondary)
            .background(
                Capsule().fill(selected ? (dotColor == nil ? selectedFill : HubTheme.surface3) : HubTheme.surface2)
            )
            .overlay(
                Capsule().strokeBorder(selected ? (dotColor ?? .clear) : .clear, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}

/// Small uppercase label at the top of a pane.
struct HubPaneLabel: View {
    let text: String
    var color: Color = HubTheme.textTertiary

    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 10, weight: .semibold))
            .tracking(0.5)
            .foregroundStyle(color)
    }
}

/// Thin vertical line between panes.
struct HubPaneDivider: View {
    var body: some View {
        Rectangle()
            .fill(HubTheme.divider)
            .frame(width: 1)
            .padding(.vertical, 4)
    }
}

/// Stand-in for views that arrive in later milestones.
struct HubPlaceholderView: View {
    let title: String
    let systemImage: String
    let milestone: String
    let summary: String

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: systemImage)
                .font(.system(size: 26, weight: .regular))
                .foregroundStyle(HubTheme.textTertiary)
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(HubTheme.textPrimary)
            Text(summary)
                .font(.system(size: 12))
                .foregroundStyle(HubTheme.textTertiary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
            Text("Coming in \(milestone)")
                .font(.system(size: 10, weight: .semibold))
                .padding(.horizontal, 8)
                .frame(height: 18)
                .background(Capsule().fill(HubTheme.surface3))
                .foregroundStyle(HubTheme.textSecondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension HubPlaceholderView {
    /// NotchHub: placeholder for each view that isn't built yet.
    static func forView(_ view: NotchViews) -> HubPlaceholderView {
        switch view {
        case .today:
            return HubPlaceholderView(title: "Today", systemImage: "checklist", milestone: "M3",
                                      summary: "Your Things 3 Today list with tag filters, tick-off and a Focus button on every task.")
        case .focus:
            return HubPlaceholderView(title: "Focus", systemImage: "timer", milestone: "M4",
                                      summary: "25/5 and 50/10 sessions with categories and notes, logged to Notion.")
        case .calendar:
            return HubPlaceholderView(title: "Calendar", systemImage: "calendar", milestone: "M5",
                                      summary: "Agenda and month view, with Join and Join + Granola on video meetings.")
        case .clipboard:
            return HubPlaceholderView(title: "Clipboard", systemImage: "doc.on.clipboard", milestone: "M8",
                                      summary: "Everything you've copied, searchable and pinnable. Shortcut ⌥⌘V.")
        default:
            return HubPlaceholderView(title: "Coming soon", systemImage: "sparkles", milestone: "a later milestone", summary: "")
        }
    }
}
