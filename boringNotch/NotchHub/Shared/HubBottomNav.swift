//
//  HubBottomNav.swift
//  boringNotch
//
//  NotchHub: tab bar as a floating capsule under the open notch (NotchNook-style),
//  instead of the upstream icon row in the header. Same visible tabs, same order as
//  Settings → Notch Hub → Tabs, so number keys, Tab/Shift+Tab and swiping still line up.
//

import SwiftUI

/// true: capsule under the open notch. false: upstream tab row in the header.
let hubNavBottomKey = "hub.nav.bottom"
/// Show tab names next to the icons in the bottom bar.
let hubNavNamesKey = "hub.nav.names"

/// Gap above the bar plus the bar itself. Added to the notch window's height (sizing/matters.swift).
let hubBottomNavGap: CGFloat = 6
let hubBottomNavHeight: CGFloat = hubBottomNavGap + 34

struct HubBottomNav: View {
    @ObservedObject var coordinator = BoringViewCoordinator.shared
    @AppStorage(hubTabOrderKey) private var tabOrder = ""
    @AppStorage(hubNavNamesKey) private var showNames = false
    @AppStorage(hubTabHiddenKey) private var hiddenTabs = hubDefaultHiddenTabs
    @Namespace private var highlight

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(visibleTabs(tabOrder, hidden: hiddenTabs).enumerated()), id: \.element.id) { index, tab in
                item(tab, number: index + 1)
            }
        }
        .padding(4)
        .background(Capsule().fill(Color.black))
        .overlay(Capsule().strokeBorder(HubTheme.divider, lineWidth: 1))
        .shadow(color: .black.opacity(0.5), radius: 6, y: 2)
    }

    private func item(_ tab: TabModel, number: Int) -> some View {
        let selected = coordinator.currentView == tab.view
        return Button {
            withAnimation(.smooth(duration: 0.25)) {
                coordinator.currentView = tab.view
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: tab.icon)
                    .font(.system(size: 12, weight: .semibold))
                if showNames {
                    Text(tab.label)
                        .font(.system(size: 11, weight: .medium))
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            .foregroundStyle(selected ? HubTheme.textPrimary : HubTheme.textTertiary)
            .padding(.horizontal, showNames ? 10 : 11)
            .frame(height: 26)
            .background {
                if selected {
                    Capsule()
                        .fill(HubTheme.surface3)
                        .matchedGeometryEffect(id: "hub.nav.highlight", in: highlight)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help("\(tab.label) (\(number))")
        .accessibilityLabel(tab.label)
    }
}
