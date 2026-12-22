//
//  HubThings.swift
//  boringNotch
//
//  NotchHub: Things 3 Today list (brief 6.2) over AppleScript. Works only on the Mac running
//  Things (there is no Things cloud API). Refresh on expand and every 60 s while open.
//

import AppKit
import Foundation

struct HubTask: Identifiable, Hashable {
    let id: String
    let title: String
    let tags: [String]
    let project: String
    let area: String

    /// "Project" or "Area", whichever the task belongs to.
    var context: String { project.isEmpty ? area : project }

    /// things:///show link used by Focus sessions and the Notion log.
    var thingsURL: String { "things:///show?id=\(id)" }
}

@MainActor
final class HubThings: ObservableObject {
    static let shared = HubThings()
    static let bundleID = "com.culturedcode.ThingsMac"
    static let undoSeconds: Double = 5

    @Published private(set) var tasks: [HubTask] = []
    @Published private(set) var allTags: [String] = []
    @Published private(set) var lastRefresh: Date?
    @Published private(set) var isRunning = false
    @Published private(set) var error: String?
    /// Ticked tasks waiting out the undo window.
    @Published private(set) var pendingDone: Set<String> = []
    @Published var filter: String = "All"
    /// NotchHub-only "top" marks: shown first on Home. Kept on this Mac; Things itself is not changed.
    @Published private(set) var topIDs: [String] = UserDefaults.standard.stringArray(forKey: HubThings.topKey) ?? []
    static let topKey = "hub.things.top"

    private var completionTasks: [String: Task<Void, Never>] = [:]
    private var isRefreshing = false

    private static let fieldSep = "\u{1F}"
    private static let rowSep = "\u{1E}"

    var tagChips: [String] {
        var seen: [String] = []
        for task in tasks {
            for tag in task.tags where !seen.contains(tag) { seen.append(tag) }
        }
        return ["All"] + seen.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    var visibleTasks: [HubTask] {
        let list = filter == "All" ? tasks : tasks.filter { $0.tags.contains(filter) }
        // Top tasks first, in the order you marked them; the rest keep Things' order.
        let top = topIDs.compactMap { id in list.first { $0.id == id } }
        return top + list.filter { !topIDs.contains($0.id) }
    }

    func isTop(_ task: HubTask) -> Bool { topIDs.contains(task.id) }

    func toggleTop(_ task: HubTask) {
        if let index = topIDs.firstIndex(of: task.id) {
            topIDs.remove(at: index)
        } else {
            topIDs.append(task.id)
        }
        UserDefaults.standard.set(topIDs, forKey: Self.topKey)
    }

    var openCount: Int { tasks.count - pendingDone.count }

    // MARK: Refresh

    /// Refreshes unless the last refresh was under `maxAge` seconds ago.
    func refreshIfStale(maxAge: TimeInterval = 20) async {
        if let lastRefresh, Date().timeIntervalSince(lastRefresh) < maxAge { return }
        await refresh()
    }

    func refresh() async {
        isRunning = NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == Self.bundleID }
        guard isRunning, !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        let script = """
        tell application id "\(Self.bundleID)"
            set fs to character id 31
            set rs to character id 30
            set out to ""
            repeat with t in to dos of list "Today"
                set pName to ""
                set aName to ""
                try
                    set p to project of t
                    if p is not missing value then
                        set pName to name of p
                        try
                            if area of p is not missing value then set aName to name of area of p
                        end try
                    end if
                end try
                try
                    if area of t is not missing value then set aName to name of area of t
                end try
                set out to out & (id of t) & fs & (name of t) & fs & (tag names of t) & fs & pName & fs & aName & rs
            end repeat
            set tagOut to ""
            repeat with g in tags
                set tagOut to tagOut & (name of g) & fs
            end repeat
            return out & rs & rs & tagOut
        end tell
        """
        do {
            let result = try await AppleScriptHelper.execute(script)
            parse(result?.stringValue ?? "")
            error = nil
            lastRefresh = Date()
        } catch {
            self.error = "Couldn't read Things. Allow Automation for Notch Hub in System Settings → Privacy & Security."
        }
    }

    private func parse(_ raw: String) {
        let parts = raw.components(separatedBy: Self.rowSep + Self.rowSep)
        let rows = (parts.first ?? "").components(separatedBy: Self.rowSep).filter { !$0.isEmpty }
        tasks = rows.compactMap { row in
            let f = row.components(separatedBy: Self.fieldSep)
            guard f.count >= 5 else { return nil }
            let tags = f[2].split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            return HubTask(id: f[0], title: f[1], tags: tags, project: f[3], area: f[4])
        }
        if parts.count > 1 {
            allTags = parts[1].components(separatedBy: Self.fieldSep).filter { !$0.isEmpty }
        }
        if filter != "All" && !tagChips.contains(filter) { filter = "All" }
        // Drop pending ticks and top marks for tasks that have left Today.
        pendingDone = pendingDone.filter { id in tasks.contains { $0.id == id } }
        let keptTop = topIDs.filter { id in tasks.contains { $0.id == id } }
        if keptTop != topIDs {
            topIDs = keptTop
            UserDefaults.standard.set(topIDs, forKey: Self.topKey)
        }
    }

    // MARK: Actions

    /// Tick: greys the task out now, completes it in Things after the undo window.
    /// Tapping again inside the window undoes it.
    func toggleDone(_ task: HubTask) {
        if pendingDone.contains(task.id) {
            completionTasks[task.id]?.cancel()
            completionTasks[task.id] = nil
            pendingDone.remove(task.id)
            return
        }
        pendingDone.insert(task.id)
        completionTasks[task.id] = Task {
            try? await Task.sleep(for: .seconds(Self.undoSeconds))
            guard !Task.isCancelled else { return }
            await complete(task)
        }
    }

    private func complete(_ task: HubTask) async {
        completionTasks[task.id] = nil
        let script = """
        tell application id "\(Self.bundleID)"
            set status of to do id "\(Self.escape(task.id))" to completed
        end tell
        """
        do {
            try await AppleScriptHelper.executeVoid(script)
            tasks.removeAll { $0.id == task.id }
            pendingDone.remove(task.id)
        } catch {
            pendingDone.remove(task.id)
            self.error = "Couldn't complete “\(task.title)” in Things."
        }
    }

    func toggleTag(_ tag: String, on task: HubTask) {
        var tags = task.tags
        if let index = tags.firstIndex(of: tag) { tags.remove(at: index) } else { tags.append(tag) }
        let joined = tags.joined(separator: ", ")
        let script = """
        tell application id "\(Self.bundleID)"
            set tag names of to do id "\(Self.escape(task.id))" to "\(Self.escape(joined))"
        end tell
        """
        if let index = tasks.firstIndex(where: { $0.id == task.id }) {
            tasks[index] = HubTask(id: task.id, title: task.title, tags: tags, project: task.project, area: task.area)
        }
        Task {
            do {
                try await AppleScriptHelper.executeVoid(script)
            } catch {
                self.error = "Couldn't update tags in Things."
                await refresh()
            }
        }
    }

    /// Opens Things' own Quick Entry (it can take typing; the notch panel can't).
    func quickAdd() {
        if let url = URL(string: "things:///add?show-quick-entry=true") {
            NSWorkspace.shared.open(url)
        }
    }

    func openThings() {
        if let url = URL(string: "things:///show?id=today") {
            NSWorkspace.shared.open(url)
        }
    }

    func show(_ task: HubTask) {
        if let url = URL(string: task.thingsURL) {
            NSWorkspace.shared.open(url)
        }
    }

    /// "▶ Focus": hand the task to the Focus tab.
    func focus(on task: HubTask) {
        HubFocusTimer.shared.prepare(title: task.title, thingsURL: task.thingsURL)
        BoringViewCoordinator.shared.currentView = .focus
    }

    private static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    }
}
