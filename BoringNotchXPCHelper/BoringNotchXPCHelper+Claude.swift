//
//  BoringNotchXPCHelper+Claude.swift
//  BoringNotchXPCHelper
//
//  NotchHub: two jobs the sandboxed app can't do itself, so the (unsandboxed) helper does them:
//  1. Read the Claude app's macOS notifications from Notification Center's database, so cloud
//     sessions and projects can show in the notch. Needs Full Disk Access for Notch Hub.
//     The database format is Apple's and undocumented: a macOS update can break this.
//  2. Add (or remove) Notch Hub's hooks in ~/.claude/settings.json for local Claude Code sessions.
//

import Foundation
import SQLite3

extension BoringNotchXPCHelper {

    /// JSON: {"status": "ok" | "noAccess" | "noDB" | "error", "maxID": Int, "items": [{id,title,subtitle,body,date}]}
    /// recordID < 0 returns only maxID, so the app starts from "now" and skips old notifications.
    @objc func claudeNotifications(after recordID: Int64, with reply: @escaping (Data?) -> Void) {
        reply(ClaudeNotificationReader.read(after: recordID))
    }

    /// port > 0 installs the hooks, port == 0 removes them. Replies nil on success, else a short error.
    @objc func installClaudeHooks(_ port: Int, holdSeconds: Int, with reply: @escaping (String?) -> Void) {
        reply(ClaudeHookInstaller.apply(port: port, holdSeconds: holdSeconds))
    }
}

enum ClaudeNotificationReader {
    private static let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    private static func candidatePaths() -> [String] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        var paths = [home + "/Library/Group Containers/group.com.apple.usernoted/db2/db"] // macOS 15+
        var buf = [CChar](repeating: 0, count: Int(PATH_MAX))
        if confstr(_CS_DARWIN_USER_DIR, &buf, buf.count) > 0 {
            let dir = String(cString: buf)
            paths.append((dir as NSString).appendingPathComponent("com.apple.notificationcenter/db2/db")) // macOS 14
        }
        return paths
    }

    static func read(after recordID: Int64) -> Data? {
        let fm = FileManager.default
        guard let path = candidatePaths().first(where: { fm.fileExists(atPath: $0) }) else {
            // Without Full Disk Access the Group Containers folder can look empty.
            return result(status: "noAccess")
        }
        var db: OpaquePointer?
        guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let db else {
            if db != nil { sqlite3_close(db) }
            return result(status: "noAccess")
        }
        defer { sqlite3_close(db) }
        sqlite3_busy_timeout(db, 500)

        var maxID: Int64 = 0
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, "SELECT IFNULL(MAX(rec_id), 0) FROM record", -1, &stmt, nil) == SQLITE_OK {
            if sqlite3_step(stmt) == SQLITE_ROW { maxID = sqlite3_column_int64(stmt, 0) }
        } else {
            sqlite3_finalize(stmt)
            // A table we can't query usually means the read was refused.
            return result(status: "noAccess")
        }
        sqlite3_finalize(stmt)
        guard recordID >= 0 else { return result(status: "ok", maxID: maxID) }

        let sql = """
        SELECT r.rec_id, r.data FROM record r JOIN app a ON a.app_id = r.app_id
        WHERE a.identifier LIKE 'com.anthropic.%' AND r.rec_id > ?1
        ORDER BY r.rec_id LIMIT 50
        """
        var items: [[String: Any]] = []
        stmt = nil
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            sqlite3_finalize(stmt)
            return result(status: "error", maxID: maxID)
        }
        sqlite3_bind_int64(stmt, 1, recordID)
        while sqlite3_step(stmt) == SQLITE_ROW {
            let id = sqlite3_column_int64(stmt, 0)
            guard let bytes = sqlite3_column_blob(stmt, 1) else { continue }
            let data = Data(bytes: bytes, count: Int(sqlite3_column_bytes(stmt, 1)))
            guard let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
                  let req = plist["req"] as? [String: Any] else { continue }
            var date = Date().timeIntervalSince1970
            if let d = plist["date"] as? Double { date = d + 978_307_200 } // Core Data epoch → Unix
            items.append([
                "id": id,
                "title": req["titl"] as? String ?? "",
                "subtitle": req["subt"] as? String ?? "",
                "body": req["body"] as? String ?? "",
                "date": date,
            ])
        }
        sqlite3_finalize(stmt)
        return result(status: "ok", maxID: maxID, items: items)
    }

    private static func result(status: String, maxID: Int64 = 0, items: [[String: Any]] = []) -> Data? {
        try? JSONSerialization.data(withJSONObject: ["status": status, "maxID": maxID, "items": items])
    }
}

enum ClaudeHookInstaller {
    /// Every hook we add points here, so we can find and replace our own entries later.
    static let marker = "/notchhub/claude"
    /// Bump when the hook entries change; the app re-installs older ones on launch.
    static let hooksVersion = 2

    static func apply(port: Int, holdSeconds: Int) -> String? {
        let fm = FileManager.default
        let dir = fm.homeDirectoryForCurrentUser.appendingPathComponent(".claude", isDirectory: true)
        let file = dir.appendingPathComponent("settings.json")
        var root: [String: Any] = [:]
        if let data = try? Data(contentsOf: file), !data.isEmpty {
            guard let parsed = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return "~/.claude/settings.json isn't valid JSON, so I left it alone."
            }
            root = parsed
            let backup = dir.appendingPathComponent("settings.json.notchhub-backup")
            if !fm.fileExists(atPath: backup.path) { try? data.write(to: backup) }
        }

        var hooks = root["hooks"] as? [String: Any] ?? [:]
        // Drop our earlier entries from every event.
        for (event, value) in hooks {
            guard var groups = value as? [[String: Any]] else { continue }
            groups.removeAll { group in
                (group["hooks"] as? [[String: Any]] ?? []).contains { ($0["url"] as? String)?.contains(marker) == true }
            }
            hooks[event] = groups.isEmpty ? nil : groups
        }

        if port > 0 {
            let url = "http://127.0.0.1:\(port)\(marker)"
            // Env vars Claude Code may put in headers: which terminal/app and tab a session runs in,
            // so Open can jump back to it.
            let envVars = ["TERM_PROGRAM", "ITERM_SESSION_ID", "TERM_SESSION_ID", "CLAUDE_CODE_ENTRYPOINT", "__CFBundleIdentifier"]
            var headers: [String: String] = ["X-NotchHub-Hooks": "\(hooksVersion)"]
            for name in envVars { headers["X-Env-\(name)"] = "$\(name)" }
            func hook(_ timeout: Int) -> [String: Any] {
                ["type": "http", "url": url, "timeout": timeout, "headers": headers, "allowedEnvVars": envVars]
            }
            func add(_ event: String, _ group: [String: Any]) {
                var groups = hooks[event] as? [[String: Any]] ?? []
                groups.append(group)
                hooks[event] = groups
            }
            add("Stop", ["hooks": [hook(5)]])
            add("Notification", ["matcher": "idle_prompt", "hooks": [hook(5)]])
            add("Notification", ["matcher": "elicitation_dialog", "hooks": [hook(5)]])
            // Questions and plans can wait longer than a yes/no, so the hook's own timeout covers 5 min.
            add("PermissionRequest", ["hooks": [hook(max(holdSeconds, 300) + 10)]])
        }
        root["hooks"] = hooks.isEmpty ? nil : hooks

        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let out = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
            try out.write(to: file, options: .atomic)
            return nil
        } catch {
            return "Couldn't write ~/.claude/settings.json: \(error.localizedDescription)"
        }
    }
}
