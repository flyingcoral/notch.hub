//
//  HubTodayViews.swift
//  boringNotch
//
//  NotchHub: Today pane on Home and the full Today tab (brief 6.2).
//

import SwiftUI

/// Tag filter chips shared by the Home pane and the Today tab.
struct HubTagChips: View {
    @ObservedObject var things = HubThings.shared

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 5) {
                ForEach(things.tagChips, id: \.self) { tag in
                    HubPill(label: tag, selected: tag == things.filter) {
                        things.filter = (tag == things.filter && tag != "All") ? "All" : tag
                    }
                }
            }
        }
    }
}

/// One task row: tick circle, title, context/tag, ▶ Focus, right-click for tags.
struct HubTaskRow: View {
    let task: HubTask
    var showsContext = false
    @ObservedObject var things = HubThings.shared
    @State private var hovering = false

    var body: some View {
        let isDone = things.pendingDone.contains(task.id)
        HStack(spacing: 8) {
            Button {
                things.toggleDone(task)
            } label: {
                ZStack {
                    Circle()
                        .strokeBorder(isDone ? HubTheme.textTertiary : HubTheme.textSecondary, lineWidth: 1.5)
                        .background(Circle().fill(isDone ? HubTheme.textTertiary : Color.clear))
                    if isDone {
                        Image(systemName: "checkmark")
                            .font(.system(size: 7, weight: .bold))
                            .foregroundStyle(Color.black)
                    }
                }
                .frame(width: 14, height: 14)
                .contentShape(Rectangle().inset(by: -6))
            }
            .buttonStyle(.plain)
            .help(isDone ? "Undo (\(Int(HubThings.undoSeconds)) s)" : "Complete in Things")

            if things.isTop(task) || (hovering && !isDone) {
                Button {
                    things.toggleTop(task)
                } label: {
                    Image(systemName: things.isTop(task) ? "star.fill" : "star")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(things.isTop(task) ? HubTheme.pinned : HubTheme.textTertiary)
                        .frame(width: 12)
                        .contentShape(Rectangle().inset(by: -4))
                }
                .buttonStyle(.plain)
                .help(things.isTop(task) ? "Remove from top" : "Mark as top: shows first on Home")
            }

            VStack(alignment: .leading, spacing: 0) {
                Text(task.title)
                    .font(.system(size: showsContext ? 13 : 12))
                    .strikethrough(isDone)
                    .foregroundStyle(isDone ? HubTheme.textTertiary : HubTheme.textPrimary)
                    .lineLimit(1)
                if showsContext && !task.context.isEmpty {
                    Text(task.context)
                        .font(.system(size: 10))
                        .foregroundStyle(HubTheme.textTertiary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 4)

            if hovering && !isDone {
                Button {
                    things.focus(on: task)
                } label: {
                    Label("Focus", systemImage: "play.fill")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Color.black)
                        .padding(.horizontal, 7)
                        .frame(height: 18)
                        .background(Capsule().fill(Color(hubHex: 0xFF9F0A)))
                }
                .buttonStyle(.plain)
                .help("Start a focus session on this task")
            } else {
                Text(showsContext ? task.tags.joined(separator: " · ") : (task.tags.first ?? ""))
                    .font(.system(size: 9))
                    .foregroundStyle(HubTheme.textTertiary)
                    .lineLimit(1)
            }
        }
        .frame(height: showsContext ? 34 : HubTheme.rowHeight)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .contextMenu {
            Button("▶ Focus on this") { things.focus(on: task) }
            Button(things.isTop(task) ? "Remove from top" : "Mark as top") { things.toggleTop(task) }
            Button("Show in Things") { things.show(task) }
            if !things.allTags.isEmpty {
                Divider()
                Menu("Tags") {
                    ForEach(things.allTags, id: \.self) { tag in
                        Button {
                            things.toggleTag(tag, on: task)
                        } label: {
                            if task.tags.contains(tag) {
                                Label(tag, systemImage: "checkmark")
                            } else {
                                Text(tag)
                            }
                        }
                    }
                }
            }
        }
    }
}

/// Empty / not-running / error states.
struct HubThingsStatus: View {
    @ObservedObject var things = HubThings.shared

    var body: some View {
        if !things.isRunning {
            VStack(alignment: .leading, spacing: 6) {
                Text("Things isn't open.")
                    .font(.system(size: 11))
                    .foregroundStyle(HubTheme.textTertiary)
                Button("Open Things") {
                    things.openThings()
                    Task {
                        try? await Task.sleep(for: .seconds(3))
                        await things.refresh()
                    }
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(HubTheme.meeting)
            }
        } else if let error = things.error {
            Text(error)
                .font(.system(size: 10))
                .foregroundStyle(HubTheme.destructive)
                .lineLimit(3)
        } else if things.lastRefresh != nil && things.tasks.isEmpty {
            Text("Nothing in Today. Nice.")
                .font(.system(size: 11))
                .foregroundStyle(HubTheme.textTertiary)
        }
    }
}

/// Refreshes on appear, then every 60 s while visible.
struct HubThingsAutoRefresh: ViewModifier {
    func body(content: Content) -> some View {
        content.task {
            await HubThings.shared.refreshIfStale()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                if Task.isCancelled { break }
                await HubThings.shared.refresh()
            }
        }
    }
}

struct HubTodayPane: View {
    @ObservedObject var things = HubThings.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                HubPaneLabel(text: "Today · Things")
                Spacer()
                Text("\(things.openCount) open")
                    .font(.system(size: 10))
                    .foregroundStyle(HubTheme.textTertiary)
                quickAddButton
            }

            HubTagChips()
            HubThingsStatus()

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(things.visibleTasks) { task in
                        HubTaskRow(task: task)
                    }
                }
            }
            .frame(maxHeight: 132)
        }
        .modifier(HubThingsAutoRefresh())
    }

    private var quickAddButton: some View {
        Button {
            things.quickAdd()
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(HubTheme.textSecondary)
                .frame(width: 20, height: 20)
                .background(Circle().fill(HubTheme.surface2))
        }
        .buttonStyle(.plain)
        .help("Quick add to Things Inbox")
    }
}

/// The Today tab: full list with project labels and every tag.
struct HubTodayView: View {
    @ObservedObject var things = HubThings.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text("Today")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(HubTheme.textPrimary)
                Text("\(things.openCount) open")
                    .font(.system(size: 12))
                    .foregroundStyle(HubTheme.textTertiary)
                Spacer()
                Button {
                    Task { await things.refresh() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(HubTheme.textTertiary)
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(HubTheme.surface2))
                }
                .buttonStyle(.plain)
                .help("Refresh")
                Button {
                    things.quickAdd()
                } label: {
                    Label("Add to Inbox", systemImage: "plus")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(HubTheme.textPrimary)
                        .padding(.horizontal, 10)
                        .frame(height: 26)
                        .background(Capsule().fill(HubTheme.surface2))
                }
                .buttonStyle(.plain)
            }

            HubTagChips()
            HubThingsStatus()

            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(things.visibleTasks) { task in
                        HubTaskRow(task: task, showsContext: true)
                        Rectangle().fill(HubTheme.divider).frame(height: 1)
                    }
                }
            }

            Text("Hover a task for ▶ Focus · right-click for tags · tick again within \(Int(HubThings.undoSeconds)) s to undo")
                .font(.system(size: 10))
                .foregroundStyle(HubTheme.textTertiary)
        }
        .padding(.horizontal, 12)
        .padding(.top, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .modifier(HubThingsAutoRefresh())
    }
}
