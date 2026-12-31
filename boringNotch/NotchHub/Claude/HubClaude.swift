//
//  HubClaude.swift
//  boringNotch
//
//  NotchHub: Claude notifications in the notch.
//  - Local Claude Code sessions (terminal, or the desktop app on Local) reach us through http hooks
//    (HubClaudeServer). Permission prompts can be allowed or denied right here.
//  - Cloud sessions and projects: we read the Claude app's own macOS notifications through the
//    helper (needs Full Disk Access). Those can only be opened, not answered.
//  - During a focus block (work phase) nothing pops: the closed notch shows a dim count only,
//    unless the project is switched on ("Let through in focus").
//

import AppKit
import Combine
import Foundation

struct HubClaudeItem: Identifiable, Equatable {
    enum Source: String { case local, cloud }
    enum Kind { case approval, question, finished, cloud }
    enum State { case open, allowed, denied, answeredInClaude }

    let id = UUID()
    let source: Source
    let kind: Kind
    /// Folder name (local) or notification title (cloud).
    let project: String
    /// Stable key for the per-project switch: "local:<cwd>" or "cloud:<title>".
    let projectKey: String
    /// One line, e.g. "Wants to run Bash".
    let headline: String
    /// Full text: the command to approve, or the message.
    let detail: String
    let date: Date
    var state: State = .open
    var seen = false

    var needsAnswer: Bool { kind == .approval && state == .open }
}

@MainActor
final class HubClaude: ObservableObject {
    static let shared = HubClaude()

    static let enabledKey = "hub.claude.enabled"
    static let cloudKey = "hub.claude.cloud"
    static let allowedKey = "hub.claude.allowed"
    static let knownKey = "hub.claude.known"
    static let holdKey = "hub.claude.hold"
    static let portKey = "hub.claude.port"
    static let defaultHold = 90
    static let maxItems = 60
    static let claudeBundleID = "com.anthropic.claudefordesktop"
    /// When one of these is in front you're already looking at Claude, so prompts aren't held.
    static let lookingAtClaudeApps: Set<String> = [
        claudeBundleID, "com.apple.Terminal", "com.googlecode.iterm2", "com.mitchellh.ghostty",
        "dev.warp.Warp-Stable", "com.microsoft.VSCode", "com.todesktop.230313mzl4w4u92", "dev.zed.Zed",
    ]

    @Published private(set) var items: [HubClaudeItem] = []
    /// Projects you've let through during focus.
    @Published private(set) var allowed: Set<String> = Set(UserDefaults.standard.stringArray(forKey: HubClaude.allowedKey) ?? [])
    /// Every project seen so far (key → display name), for Settings.
    @Published private(set) var known: [String: String] = (UserDefaults.standard.dictionary(forKey: HubClaude.knownKey) as? [String: String]) ?? [:]
    @Published private(set) var serverError: String?
    /// "ok", "noAccess", "noDB", "error", or nil before the first read / when cloud is off.
    @Published private(set) var cloudStatus: String?
    @Published private(set) var hookMessage: String?

    private let server = HubClaudeServer()
    private var replies: [UUID: HubClaudeReply] = [:]
    private var lastCloudID: Int64 = -1
    private var cloudTask: Task<Void, Never>?
    private var started = false
    private var cancellables: Set<AnyCancellable> = []

    var isEnabled: Bool { UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true }
    var cloudEnabled: Bool { UserDefaults.standard.object(forKey: Self.cloudKey) as? Bool ?? true }
    var holdSeconds: Int {
        let v = UserDefaults.standard.integer(forKey: Self.holdKey)
        return v > 0 ? v : Self.defaultHold
    }
    var port: Int {
        let v = UserDefaults.standard.integer(forKey: Self.portKey)
        return v > 0 ? v : HubClaudeServer.defaultPort
    }

    /// Work phase of a focus block. Breaks count as free time.
    var inFocus: Bool { HubFocusTimer.shared.phase == .work }

    func letsThrough(_ key: String) -> Bool { !inFocus || allowed.contains(key) }

    /// Unseen items that may interrupt now.
    var loudCount: Int { items.filter { !$0.seen && letsThrough($0.projectKey) }.count }
    /// Unseen items held back by focus.
    var quietCount: Int { items.filter { !$0.seen && !letsThrough($0.projectKey) }.count }
    var waitingApproval: Bool { items.contains { $0.needsAnswer && replies[$0.id] != nil } }

    private init() {}

    func start() {
        guard !started else { return }
        started = true
        server.onEvent = { [weak self] json, reply in self?.handleHook(json, reply: reply) }
        server.onStatus = { [weak self] error in self?.serverError = error }
        applySettings()
        HubFocusTimer.shared.$phase
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.objectWillChange.send(); HubLiveState.shared.recompute() }
            .store(in: &cancellables)
    }

    /// Re-read the switches in Settings.
    func applySettings() {
        if isEnabled { server.start(port: port) } else { server.stop(); serverError = nil }
        cloudTask?.cancel()
        cloudTask = nil
        if isEnabled && cloudEnabled {
            cloudTask = Task { [weak self] in
                while !Task.isCancelled {
                    await self?.pollCloud()
                    try? await Task.sleep(for: .seconds(4))
                }
            }
        } else {
            cloudStatus = nil
        }
    }

    // MARK: Actions

    func allow(_ item: HubClaudeItem) { answer(item, allow: true) }
    func deny(_ item: HubClaudeItem) { answer(item, allow: false) }

    func setAllowed(_ key: String, _ on: Bool) {
        if on { allowed.insert(key) } else { allowed.remove(key) }
        UserDefaults.standard.set(Array(allowed), forKey: Self.allowedKey)
        HubLiveState.shared.recompute()
    }

    func markAllSeen() {
        guard items.contains(where: { !$0.seen }) else { return }
        for i in items.indices { items[i].seen = true }
        HubLiveState.shared.recompute()
    }

    func dismiss(_ item: HubClaudeItem) {
        replies.removeValue(forKey: item.id)?.send()
        items.removeAll { $0.id == item.id }
        HubLiveState.shared.recompute()
    }

    func clearFinished() {
        items.removeAll { !$0.needsAnswer }
        HubLiveState.shared.recompute()
    }

    func forgetProject(_ key: String) {
        known.removeValue(forKey: key)
        UserDefaults.standard.set(known, forKey: Self.knownKey)
        setAllowed(key, false)
    }

    /// Bring Claude to the front: the desktop app if it's running (it holds cloud work and projects),
    /// else a terminal. There's no link to the exact thread, so you land in the app.
    func open(_ item: HubClaudeItem) {
        let running = NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier)
        let order = item.source == .cloud
            ? [Self.claudeBundleID]
            : [Self.claudeBundleID, "com.mitchellh.ghostty", "com.googlecode.iterm2", "dev.warp.Warp-Stable", "com.apple.Terminal"]
        if let id = order.first(where: { running.contains($0) }),
           let app = NSRunningApplication.runningApplications(withBundleIdentifier: id).first {
            app.activate()
        } else if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.claudeBundleID) {
            NSWorkspace.shared.openApplication(at: url, configuration: .init())
        } else if let web = URL(string: "https://claude.ai/code") {
            NSWorkspace.shared.open(web)
        }
        if let i = items.firstIndex(where: { $0.id == item.id }) { items[i].seen = true }
        HubLiveState.shared.recompute()
    }

    func installHooks(remove: Bool = false) {
        hookMessage = remove ? "Removing…" : "Adding…"
        Task {
            let error = await XPCHelperClient.shared.installClaudeHooks(port: remove ? 0 : port, holdSeconds: holdSeconds)
            hookMessage = error ?? (remove
                ? "Removed. Claude Code no longer talks to Notch Hub."
                : "Added to ~/.claude/settings.json. New Claude Code sessions pick it up; restart running ones.")
        }
    }

    // MARK: Local hooks

    private func handleHook(_ json: [String: Any], reply: HubClaudeReply) {
        guard isEnabled else { reply.send(); return }
        let event = json["hook_event_name"] as? String ?? ""
        let cwd = json["cwd"] as? String ?? ""
        let project = cwd.isEmpty ? "Claude Code" : (cwd as NSString).lastPathComponent
        let key = "local:\(cwd)"

        switch event {
        case "PermissionRequest":
            let tool = json["tool_name"] as? String ?? "a tool"
            let detail = Self.describe(json["tool_input"])
            let item = HubClaudeItem(source: .local, kind: .approval, project: project, projectKey: key,
                                     headline: "Wants to use \(tool)", detail: detail, date: Date())
            add(item)
            let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
            if letsThrough(key) && !Self.lookingAtClaudeApps.contains(front) {
                // Hold the reply: Claude Code waits for your tap (or asks itself after the hold).
                replies[item.id] = reply
                let hold = holdSeconds
                Task { [weak self] in
                    try? await Task.sleep(for: .seconds(hold))
                    self?.expire(item.id)
                }
            } else {
                reply.send()
                mark(item.id, .answeredInClaude)
            }
        case "Notification":
            reply.send()
            let message = json["message"] as? String ?? "Claude needs your input"
            add(HubClaudeItem(source: .local, kind: .question, project: project, projectKey: key,
                              headline: "Needs you", detail: message, date: Date()))
        case "Stop":
            reply.send()
            let last = json["last_assistant_message"] as? String ?? ""
            add(HubClaudeItem(source: .local, kind: .finished, project: project, projectKey: key,
                              headline: "Finished", detail: last.isEmpty ? "Your turn." : last, date: Date()))
        default:
            reply.send()
        }
    }

    private func answer(_ item: HubClaudeItem, allow: Bool) {
        guard let reply = replies.removeValue(forKey: item.id) else { return }
        let decision = allow
            ? #"{"behavior":"allow"}"#
            : #"{"behavior":"deny","message":"Denied from Notch Hub"}"#
        reply.send(#"{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":\#(decision)}}"#)
        mark(item.id, allow ? .allowed : .denied)
    }

    private func expire(_ id: UUID) {
        guard let reply = replies.removeValue(forKey: id) else { return }
        reply.send()
        mark(id, .answeredInClaude)
    }

    private func mark(_ id: UUID, _ state: HubClaudeItem.State) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].state = state
        if state != .open { items[i].seen = true }
        HubLiveState.shared.recompute()
    }

    private func add(_ item: HubClaudeItem) {
        // A new "finished"/"needs you" from the same project replaces the older unanswered ones.
        if item.kind != .approval {
            items.removeAll { $0.projectKey == item.projectKey && $0.kind == item.kind && !$0.needsAnswer }
        }
        items.insert(item, at: 0)
        if items.count > Self.maxItems {
            let dropped = items[Self.maxItems...].filter { !$0.needsAnswer }.map(\.id)
            items.removeAll { dropped.contains($0.id) }
        }
        if known[item.projectKey] != item.project {
            known[item.projectKey] = item.project
            UserDefaults.standard.set(known, forKey: Self.knownKey)
        }
        HubLiveState.shared.recompute()
    }

    /// The command or file an approval is about, shown in full so you never approve blind.
    private static func describe(_ input: Any?) -> String {
        guard let dict = input as? [String: Any] else { return "" }
        for field in ["command", "file_path", "url", "pattern", "query", "path"] {
            if let value = dict[field] as? String, !value.isEmpty {
                var text = value
                if let description = dict["description"] as? String, !description.isEmpty { text += "\n\(description)" }
                return text
            }
        }
        guard let data = try? JSONSerialization.data(withJSONObject: dict, options: [.prettyPrinted, .sortedKeys]),
              let text = String(data: data, encoding: .utf8) else { return "" }
        return text
    }

    // MARK: Cloud (Claude app notifications)

    private func pollCloud() async {
        guard let data = await XPCHelperClient.shared.claudeNotifications(after: lastCloudID),
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            cloudStatus = "error"
            return
        }
        let status = json["status"] as? String ?? "error"
        if cloudStatus != status { cloudStatus = status }
        guard status == "ok" else { return }
        let maxID = (json["maxID"] as? NSNumber)?.int64Value ?? 0
        if lastCloudID < 0 || maxID < lastCloudID {
            // First read (or the database was reset): start from now, skip what's already there.
            lastCloudID = maxID
            return
        }
        for entry in json["items"] as? [[String: Any]] ?? [] {
            let id = (entry["id"] as? NSNumber)?.int64Value ?? 0
            lastCloudID = max(lastCloudID, id)
            let title = (entry["title"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let subtitle = entry["subtitle"] as? String ?? ""
            let body = entry["body"] as? String ?? ""
            if isDuplicateOfLocal(body) { continue }
            let project = title.isEmpty ? "Claude" : title
            let text = [subtitle, body].filter { !$0.isEmpty }.joined(separator: "\n")
            let date = Date(timeIntervalSince1970: (entry["date"] as? Double) ?? Date().timeIntervalSince1970)
            add(HubClaudeItem(source: .cloud, kind: .cloud, project: project, projectKey: "cloud:\(project)",
                              headline: subtitle.isEmpty ? "Update" : subtitle, detail: body.isEmpty ? text : body, date: date))
        }
    }

    /// The desktop app also notifies for its local sessions, which already came in through hooks.
    private func isDuplicateOfLocal(_ body: String) -> Bool {
        let probe = String(body.prefix(40)).trimmingCharacters(in: .whitespacesAndNewlines)
        guard probe.count >= 8 else { return false }
        let recent = Date().addingTimeInterval(-60)
        return items.contains { $0.source == .local && $0.date > recent && $0.detail.contains(probe) }
    }
}
