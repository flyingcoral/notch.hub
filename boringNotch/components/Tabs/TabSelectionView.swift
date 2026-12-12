//
//  TabSelectionView.swift
//  boringNotch
//
//  Created by Hugo Persson on 2024-08-25.
//

import SwiftUI

struct TabModel: Identifiable {
    var id: String { label }
    let label: String
    let icon: String
    let view: NotchViews
}

// NotchHub: default order Home · Music · Today · Focus · Calendar · Tray (Shelf) · Clipboard.
// The order can be changed in Settings → Notch Hub → Tabs (stored as comma-separated labels).
let defaultTabs = [
    TabModel(label: "Home", icon: "house.fill", view: .home),
    TabModel(label: "Music", icon: "music.note", view: .music),
    TabModel(label: "Today", icon: "checklist", view: .today),
    TabModel(label: "Focus", icon: "timer", view: .focus),
    TabModel(label: "Calendar", icon: "calendar", view: .calendar),
    TabModel(label: "Tray", icon: "tray.fill", view: .shelf),
    TabModel(label: "Clipboard", icon: "doc.on.clipboard", view: .clipboard)
]

let hubTabOrderKey = "hub.tabs.order"

/// Tabs in the user's order. Unknown labels are dropped; tabs missing from the saved
/// order (e.g. added in a later version) go at the end.
func orderedTabs(_ saved: String) -> [TabModel] {
    let labels = saved.split(separator: ",").map { String($0) }
    var result = labels.compactMap { label in defaultTabs.first { $0.label == label } }
    result += defaultTabs.filter { tab in !result.contains { $0.label == tab.label } }
    return result
}

var tabs: [TabModel] { orderedTabs(UserDefaults.standard.string(forKey: hubTabOrderKey) ?? "") }

struct TabSelectionView: View {
    @ObservedObject var coordinator = BoringViewCoordinator.shared
    @AppStorage(hubTabOrderKey) private var tabOrder = ""
    @Namespace var animation
    var body: some View {
        HStack(spacing: 0) {
            ForEach(orderedTabs(tabOrder)) { tab in
                    TabButton(label: tab.label, icon: tab.icon, selected: coordinator.currentView == tab.view) {
                        withAnimation(.smooth) {
                            coordinator.currentView = tab.view
                        }
                    }
                    .frame(height: 26)
                    .foregroundStyle(tab.view == coordinator.currentView ? .white : .gray)
                    .background {
                        if tab.view == coordinator.currentView {
                            Capsule()
                                .fill(coordinator.currentView == tab.view ? Color(nsColor: .secondarySystemFill) : Color.clear)
                                .matchedGeometryEffect(id: "capsule", in: animation)
                        } else {
                            Capsule()
                                .fill(coordinator.currentView == tab.view ? Color(nsColor: .secondarySystemFill) : Color.clear)
                                .matchedGeometryEffect(id: "capsule", in: animation)
                                .hidden()
                        }
                    }
            }
        }
        .clipShape(Capsule())
    }
}

#Preview {
    BoringHeader().environmentObject(BoringViewModel())
}
