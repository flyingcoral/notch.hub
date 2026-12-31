//
//  HubClaude.swift
//  boringNotch
//
//  NotchHub: Claude notifications in the notch.
//  - Local Claude Code sessions (terminal, or the desktop app on Local) reach us through http hooks
//    (HubClaudeServer). From the notch you can allow/deny a permission, pick an answer to Claude's
//    multiple-choice question, or approve a plan / send feedback on it.
//  - Cloud sessions and projects (optional, off unless Notch Hub has Full Disk Access): we read the
//    Claude app's own macOS notifications through the helper. Those can only be opened.
//  - During a focus block (work phase) nothing pops: the closed notch shows a dim count only,
//    unless the project is let through.
//

import AppKit
import Combine
import Foundation

/// Where a local session runs, from the env vars the hooks send as headers.
struct HubClaudeOrigin: Equatable {
    var bundleID: String?
    var termProgram: String?
    var itermSessionID: String?
    var entrypoint: String?

    var isDesktopApp: Bool { entrypoint == "claude-desktop" || bundleID == HubClaude.claudeBundleID }

    var appName: String {
        if isDesktopApp { return "Claude app" }
        switch termProgram ?? "" {
        case "iTerm.app": return "iTerm"
        case "Apple_Terminal": return "Terminal"
        case "ghostty": return "Ghostty"
        case "WarpTerminal": return "Warp"
        case "vscode": return "VS Code"
        default: break
        }
        if let id = bundleID, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        }
        return "Terminal"
    }
}

struct HubClaudeOption: Equatable, Hashable {
    let label: String
    let detail: String
}

struct HubClaudeQuestion: Equatable {
    let question: String
    let header: String
    let options: [HubClaudeOption]
    let multiSelect: Bool
}

struct HubClaudeItem: Identifiable, Equatable {
    enum Source: String { case local, cloud }
    enum Kind { case approval, question, plan, needsYou, finished, cloud }
    enum State { case open, allowed, denied, answered, answeredInClaude }

    let id = UUID()
    let source: Source
    let kind: Kind
    /// Folder name (local) or notification title (cloud).
    let project: String
    /// Stable key for the per-project switch: "local:<cwd>" or "cloud:<title>".
    let projectKey: String
    /// One line in plain words, e.g. "Run a command" or "Finished".
    let headline: String
    /// Full text: the command to approve, the plan, or the message.
    let detail: String
    let date: Date
    var origin = HubClaudeOrigin()
    var questions: [HubClaudeQuestion] = []
    var state: State = .open
    var seen = false
    /// What you answered, shown after the row is done.
    var answerNote: String?

    var needsAnswer: Bool { [.approval, .question, .plan].contains(kind) && state == .open }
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
    static let hooksVersionKey = "hub.claude.hooksVersion"
    static let currentHooksVersion = 2
    static let defaultHold = 90
    /// Questions and plans take longer to read than a yes/no.
    static let longHold = 300
    static let maxItems = 60
    nonisolated static let claudeBundleID = "com.anthropic.claudefordesktop"
    static let itermBundleID = "com.googlecode.iterm2"
    /// When one of these is in front you're already looking at Claude, so prompts aren't held.
    static let lookingAtClaudeApps: Set<String> = [
        claudeBundleID, "com.apple.Terminal", itermBundleID, "com.mitchellh.ghostty",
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
    private var toolInputs: [UUID: [String: Any]] = [:]
    private var lastCloudID: Int64 = -1
    private var cloudTask: Task<Void, Never>?
    private var started = false
    private var cancellables: Set<AnyCancellable> = []

    var isEnabled: Bool { UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true }
    /// Off by default: it needs Full Disk Access, which macOS only grants as whole-disk access.
    var cloudEnabled: Bool { UserDefaults.standard.object(forKey: Self.cloudKey) as? Bool ?? false }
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
    func canAnswer(_ item: HubClaudeItem) -> Bool { item.needsAnswer && replies[item.id] != nil }

    private init() {}

    func start() {
        guard !started else { return }
        started = true
        server.onEvent = { [weak self] json, headers, reply in self?.handleHook(json, headers: headers, reply: reply) }
        server.onStatus = { [weak self] error in self?.serverError = error }
        applySettings()
        HubFocusTimer.shared.$phase
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.objectWillChange.send(); HubLiveState.shared.recompute() }
            .store(in: &cancellables)
        // Hooks added by an older build lack the headers Open needs: refresh them once.
        let installed = UserDefaults.standard.integer(forKey: Self.hooksVersionKey)
        if isEnabled && installed < Self.currentHooksVersion && (installed > 0 || !known.isEmpty) {
            installHooks()
        }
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

    // MARK: Answers

    func allow(_ item: HubClaudeItem) {
        respond(item, decision: #"{"behavior":"allow"}"#, state: .allowed, note: nil)
    }

    func deny(_ item: HubClaudeItem) {
        respond(item, decision: #"{"behavior":"deny","message":"Denied from Notch Hub"}"#, state: .denied, note: nil)
    }

    /// Answer Claude's AskUserQuestion. `picks` maps question text → chosen labels.
    func answer(_ item: HubClaudeItem, picks: [String: [String]]) {
        var input = toolInputs[item.id] ?? [:]
        var answers: [String: String] = [:]
        for (question, labels) in picks where !labels.isEmpty { answers[question] = labels.joined(separator: ", ") }
        input["answers"] = answers
        let decision: [String: Any] = ["behavior": "allow", "updatedInput": input]
        guard let data = try? JSONSerialization.data(withJSONObject: decision),
              let json = String(data: data, encoding: .utf8) else { return }
        respond(item, decision: json, state: .answered, note: answers.values.sorted().joined(separator: " · "))
    }

    func approvePlan(_ item: HubClaudeItem) {
        respond(item, decision: #"{"behavior":"allow"}"#, state: .answered, note: "Plan approved")
    }

    func sendPlanFeedback(_ item: HubClaudeItem, _ feedback: String) {
        let text = feedback.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let decision: [String: Any] = ["behavior": "deny", "message": text]
        guard let data = try? JSONSerialization.data(withJSONObject: decision),
              let json = String(data: data, encoding: .utf8) else { return }
        respond(item, decision: json, state: .answered, note: "Feedback sent")
    }

    /// Let Claude ask in its own window instead, and go there.
    func answerInClaude(_ item: HubClaudeItem) {
        replies.removeValue(forKey: item.id)?.send()
        toolInputs.removeValue(forKey: item.id)
        mark(item.id, .answeredInClaude)
        open(item)
    }

    private func respond(_ item: HubClaudeItem, decision: String, state: HubClaudeItem.State, note: String?) {
        guard let reply = replies.removeValue(forKey: item.id) else { return }
        toolInputs.removeValue(forKey: item.id)
        reply.send(#"{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":\#(decision)}}"#)
        if let i = items.firstIndex(where: { $0.id == item.id }) { items[i].answerNote = note }
        mark(item.id, state)
    }

    // MARK: Other actions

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
        toolInputs.removeValue(forKey: item.id)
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

    /// Go to where the session runs: the exact iTerm tab when we know it, else the app that ran it.
    /// The Claude app has no link to one of its existing sessions, so for it we bring the app forward.
    func open(_ item: HubClaudeItem) {
        let origin = item.origin
        if item.source == .local, let session = origin.itermSessionID, selectITermSession(session) {
            // done
        } else if item.source == .cloud || origin.isDesktopApp {
            activate(Self.claudeBundleID)
        } else if activate(origin.bundleID) {
            // done
        } else if !activate(Self.bundleID(forTermProgram: origin.termProgram)) {
            activate(Self.claudeBundleID)
        }
        if let i = items.firstIndex(where: { $0.id == item.id }) { items[i].seen = true }
        HubLiveState.shared.recompute()
    }

    @discardableResult
    private func activate(_ bundleID: String?) -> Bool {
        guard let bundleID, !bundleID.isEmpty else { return false }
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first {
            app.activate()
            return true
        }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            NSWorkspace.shared.openApplication(at: url, configuration: .init())
            return true
        }
        return false
    }

    private static func bundleID(forTermProgram program: String?) -> String? {
        switch program ?? "" {
        case "iTerm.app": return itermBundleID
        case "Apple_Terminal": return "com.apple.Terminal"
        case "ghostty": return "com.mitchellh.ghostty"
        case "WarpTerminal": return "dev.warp.Warp-Stable"
        case "vscode": return "com.microsoft.VSCode"
        default: return nil
        }
    }

    /// ITERM_SESSION_ID looks like "w0t1p0:UUID"; iTerm's AppleScript knows sessions by that UUID.
    private func selectITermSession(_ raw: String) -> Bool {
        let uuid = raw.split(separator: ":").last.map(String.init) ?? raw
        guard uuid.range(of: #"^[A-Fa-f0-9-]{8,}$"#, options: .regularExpression) != nil else { return false }
        let source = """
        tell application id "\(Self.itermBundleID)"
            repeat with w in windows
                repeat with t in tabs of w
                    repeat with s in sessions of t
                        if (unique id of s) is "\(uuid)" then
                            tell s to select
                            tell t to select
                            set index of w to 1
                            activate
                            return true
                        end if
                    end repeat
                end repeat
            end repeat
        end tell
        return false
        """
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        return error == nil && result?.booleanValue == true
    }

    func installHooks(remove: Bool = false) {
        hookMessage = remove ? "Removing…" : "Adding…"
        Task {
            let error = await XPCHelperClient.shared.installClaudeHooks(port: remove ? 0 : port, holdSeconds: holdSeconds)
            if error == nil {
                UserDefaults.standard.set(remove ? 0 : Self.currentHooksVersion, forKey: Self.hooksVersionKey)
            }
            hookMessage = error ?? (remove
                ? "Removed. Claude Code no longer talks to Notch Hub."
                : "Hooks are in ~/.claude/settings.json. New Claude Code sessions pick them up; restart running ones.")
        }
    }

    // MARK: Local hooks

    private func handleHook(_ json: [String: Any], headers: [String: String], reply: HubClaudeReply) {
        guard isEnabled else { reply.send(); return }
        let event = json["hook_event_name"] as? String ?? ""
        let cwd = json["cwd"] as? String ?? ""
        let project = cwd.isEmpty ? "Claude Code" : (cwd as NSString).lastPathComponent
        let key = "local:\(cwd)"
        let origin = Self.origin(from: headers)

        switch event {
        case "PermissionRequest":
            let tool = json["tool_name"] as? String ?? ""
            let input = json["tool_input"] as? [String: Any] ?? [:]
            var item: HubClaudeItem
            var hold = holdSeconds
            switch tool {
            case "AskUserQuestion":
                let questions = Self.parseQuestions(input)
                item = HubClaudeItem(source: .local, kind: .question, project: project, projectKey: key,
                                     headline: questions.count == 1 ? "Has a question" : "Has \(questions.count) questions",
                                     detail: questions.map(\.question).joined(separator: "\n"), date: Date(), origin: origin,
                                     questions: questions)
                hold = max(hold, Self.longHold)
            case "ExitPlanMode":
                item = HubClaudeItem(source: .local, kind: .plan, project: project, projectKey: key,
                                     headline: "Plan ready for review", detail: input["plan"] as? String ?? "",
                                     date: Date(), origin: origin)
                hold = max(hold, Self.longHold)
            default:
                let (headline, detail) = Self.describe(tool: tool, input: input)
                item = HubClaudeItem(source: .local, kind: .approval, project: project, projectKey: key,
                                     headline: headline, detail: detail, date: Date(), origin: origin)
            }
            add(item)
            let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
            if letsThrough(key) && !Self.lookingAtClaudeApps.contains(front) {
                // Hold the reply: Claude Code waits for your answer here (or asks itself after the hold).
                replies[item.id] = reply
                toolInputs[item.id] = input
                let id = item.id
                Task { [weak self] in
                    try? await Task.sleep(for: .seconds(hold))
                    self?.expire(id)
                }
            } else {
                reply.send()
                mark(item.id, .answeredInClaude)
            }
        case "Notification":
            reply.send()
            let message = json["message"] as? String ?? "Claude is waiting for you"
            add(HubClaudeItem(source: .local, kind: .needsYou, project: project, projectKey: key,
                              headline: "Waiting for you", detail: Self.plain(message) ?? message, date: Date(), origin: origin))
        case "Stop":
            reply.send()
            let summary = Self.plain(json["last_assistant_message"] as? String ?? "")
            add(HubClaudeItem(source: .local, kind: .finished, project: project, projectKey: key,
                              headline: "Finished, your turn",
                              detail: summary ?? "Its last reply was code or data. Open it to read it.",
                              date: Date(), origin: origin))
        default:
            reply.send()
        }
    }

    private static func origin(from headers: [String: String]) -> HubClaudeOrigin {
        func env(_ name: String) -> String? {
            let value = headers["x-env-\(name.lowercased())"]?.trimmingCharacters(in: .whitespaces)
            return (value?.isEmpty ?? true) ? nil : value
        }
        return HubClaudeOrigin(bundleID: env("__CFBundleIdentifier"), termProgram: env("TERM_PROGRAM"),
                               itermSessionID: env("ITERM_SESSION_ID"), entrypoint: env("CLAUDE_CODE_ENTRYPOINT"))
    }

    private static func parseQuestions(_ input: [String: Any]) -> [HubClaudeQuestion] {
        (input["questions"] as? [[String: Any]] ?? []).compactMap { q in
            guard let text = q["question"] as? String else { return nil }
            let options = (q["options"] as? [[String: Any]] ?? []).compactMap { o -> HubClaudeOption? in
                guard let label = o["label"] as? String else { return nil }
                return HubClaudeOption(label: label, detail: o["description"] as? String ?? "")
            }
            return HubClaudeQuestion(question: text, header: q["header"] as? String ?? "",
                                     options: options, multiSelect: q["multiSelect"] as? Bool ?? false)
        }
    }

    /// Plain words for what's being approved, plus the exact command/file so you never approve blind.
    private static func describe(tool: String, input: [String: Any]) -> (String, String) {
        func file(_ key: String) -> String { ((input[key] as? String ?? "") as NSString).lastPathComponent }
        let description = input["description"] as? String
        switch tool {
        case "Bash":
            let command = input["command"] as? String ?? ""
            return ("Run a command", [description, command].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n"))
        case "Edit", "MultiEdit":
            return ("Edit \(file("file_path"))", input["file_path"] as? String ?? "")
        case "Write":
            return ("Write \(file("file_path"))", input["file_path"] as? String ?? "")
        case "NotebookEdit":
            return ("Edit \(file("notebook_path"))", input["notebook_path"] as? String ?? "")
        case "Read":
            return ("Read \(file("file_path"))", input["file_path"] as? String ?? "")
        case "WebFetch":
            let url = input["url"] as? String ?? ""
            return ("Open \(URL(string: url)?.host ?? "a web page")", url)
        case "WebSearch":
            return ("Search the web", input["query"] as? String ?? "")
        default:
            if tool.hasPrefix("mcp__") {
                let parts = tool.components(separatedBy: "__")
                let server = parts.count > 1 ? parts[1] : ""
                let action = parts.count > 2 ? parts[2...].joined(separator: " ") : tool
                return ("Use \(action.replacingOccurrences(of: "_", with: " ")) (\(server))", Self.json(input))
            }
            return ("Use \(tool.isEmpty ? "a tool" : tool)", Self.json(input))
        }
    }

    private static func json(_ input: [String: Any]) -> String {
        guard !input.isEmpty,
              let data = try? JSONSerialization.data(withJSONObject: input, options: [.prettyPrinted, .sortedKeys]),
              let text = String(data: data, encoding: .utf8) else { return "" }
        return text
    }

    /// Readable text from a Claude reply: drops code blocks and Markdown marks.
    /// nil when nothing readable is left (e.g. the reply was only JSON or code).
    static func plain(_ text: String) -> String? {
        var lines: [String] = []
        var inCode = false
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") { inCode.toggle(); continue }
            if inCode || line.isEmpty { continue }
            if let first = line.first, "|{}[]\"".contains(first) { continue }
            var clean = line
            for mark in ["**", "__", "`", "### ", "## ", "# ", "> "] { clean = clean.replacingOccurrences(of: mark, with: "") }
            if clean.hasPrefix("- ") || clean.hasPrefix("* ") { clean = "• " + clean.dropFirst(2) }
            if clean.count >= 2 { lines.append(clean) }
        }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    private func expire(_ id: UUID) {
        guard let reply = replies.removeValue(forKey: id) else { return }
        toolInputs.removeValue(forKey: id)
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
        // A new "finished"/"waiting" from the same project replaces the older one.
        let replaceable: [HubClaudeItem.Kind] = [.finished, .needsYou]
        if replaceable.contains(item.kind) {
            items.removeAll { $0.projectKey == item.projectKey && replaceable.contains($0.kind) }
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
