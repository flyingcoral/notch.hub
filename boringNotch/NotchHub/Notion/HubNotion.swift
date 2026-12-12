//
//  HubNotion.swift
//  boringNotch
//
//  NotchHub: writes each focus session to the Notion "Focus Log" database (brief 6.3).
//  Token in the Keychain. Offline or failing rows wait in a local queue and retry.
//  API version 2025-09-03: pages are created under the database's data source.
//  Properties are matched by name; any the database lacks are skipped, and the
//  title goes into whichever property is the title.
//

import Foundation

@MainActor
final class HubNotion: ObservableObject {
    static let shared = HubNotion()

    static let databaseKey = "hub.notion.database"
    private static let tokenAccount = "notion.token"
    private static let queueKey = "hub.notion.queue"
    private static let version = "2025-09-03"

    @Published private(set) var pendingCount = 0
    @Published private(set) var lastError: String?
    @Published private(set) var status: String?

    private var queue: [HubFocusRecord] = [] { didSet { pendingCount = queue.count; saveQueue() } }
    private var schema: (dataSourceID: String, titleName: String, properties: [String: String])?
    private var isFlushing = false

    var hasToken: Bool { HubKeychain.get(Self.tokenAccount) != nil }

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.queueKey),
           let saved = try? JSONDecoder().decode([HubFocusRecord].self, from: data) {
            queue = saved
            pendingCount = saved.count
        }
    }

    // MARK: Settings

    func setToken(_ token: String) {
        HubKeychain.set(token.trimmingCharacters(in: .whitespacesAndNewlines), for: Self.tokenAccount)
        schema = nil
        objectWillChange.send()
    }

    func databaseChanged() {
        schema = nil
    }

    /// Accepts a Notion database URL or a bare ID; returns the 32-hex ID with dashes removed.
    static func databaseID(from input: String) -> String? {
        let hex = input.lowercased().replacingOccurrences(of: "-", with: "")
        guard let range = hex.range(of: "[0-9a-f]{32}", options: .regularExpression) else { return nil }
        return String(hex[range])
    }

    func testConnection() async {
        status = nil
        lastError = nil
        schema = nil
        do {
            let schema = try await loadSchema()
            let wanted = ["Profile", "Category", "Date", "Planned min", "Actual min", "Outcome", "Notes", "Things task"]
            let missing = wanted.filter { schema.properties[$0] == nil }
            status = missing.isEmpty
                ? "Connected. All Focus Log columns found."
                : "Connected. Missing columns (will be skipped): \(missing.joined(separator: ", "))"
            await flush()
        } catch {
            lastError = error.localizedDescription
        }
    }

    // MARK: Logging

    func log(_ record: HubFocusRecord) {
        queue.append(record)
        Task { await flush() }
    }

    /// Sends queued rows. Stops at the first failure and keeps the rest for later.
    func flush() async {
        guard !isFlushing, !queue.isEmpty, hasToken, configuredDatabaseID != nil else { return }
        isFlushing = true
        defer { isFlushing = false }
        while let record = queue.first {
            do {
                let pageID = try await createPage(for: record)
                queue.removeFirst()
                HubFocusTimer.shared.setNotionPageID(pageID, for: record.id)
                lastError = nil
            } catch {
                lastError = error.localizedDescription
                return
            }
        }
    }

    func updateNotes(for record: HubFocusRecord) {
        if let index = queue.firstIndex(where: { $0.id == record.id }) {
            queue[index].notes = record.notes
            return
        }
        guard let pageID = record.notionPageID else { return }
        Task {
            do {
                let schema = try await loadSchema()
                guard schema.properties["Notes"] == "rich_text" else { return }
                let body: [String: Any] = ["properties": ["Notes": Self.richText(record.notes)]]
                _ = try await send("PATCH", "/pages/\(pageID)", body: body)
            } catch {
                lastError = error.localizedDescription
            }
        }
    }

    // MARK: Requests

    private var configuredDatabaseID: String? {
        Self.databaseID(from: UserDefaults.standard.string(forKey: Self.databaseKey) ?? "")
    }

    private func loadSchema() async throws -> (dataSourceID: String, titleName: String, properties: [String: String]) {
        if let schema { return schema }
        guard let databaseID = configuredDatabaseID else { throw HubNotionError.missingDatabase }

        let database = try await send("GET", "/databases/\(databaseID)")
        guard let sources = database["data_sources"] as? [[String: Any]],
              let dataSourceID = sources.first?["id"] as? String else {
            throw HubNotionError.unexpected("No data source in that database.")
        }
        let source = try await send("GET", "/data_sources/\(dataSourceID)")
        let rawProperties = source["properties"] as? [String: [String: Any]] ?? [:]
        var properties: [String: String] = [:]
        var titleName = "Title"
        for (name, value) in rawProperties {
            let type = value["type"] as? String ?? ""
            properties[name] = type
            if type == "title" { titleName = name }
        }
        let result = (dataSourceID: dataSourceID, titleName: titleName, properties: properties)
        schema = result
        return result
    }

    private func createPage(for record: HubFocusRecord) async throws -> String {
        let schema = try await loadSchema()
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]

        var properties: [String: Any] = [
            schema.titleName: ["title": [["text": ["content": record.title]]]],
        ]
        func put(_ name: String, type: String, _ value: Any) {
            if schema.properties[name] == type { properties[name] = value }
        }
        put("Profile", type: "select", ["select": ["name": record.profileName]])
        put("Category", type: "select", ["select": ["name": record.categoryName]])
        put("Date", type: "date", ["date": ["start": iso.string(from: record.start), "end": iso.string(from: record.end)]])
        put("Planned min", type: "number", ["number": record.plannedMinutes])
        put("Actual min", type: "number", ["number": record.actualMinutes])
        put("Outcome", type: "select", ["select": ["name": record.outcome.rawValue]])
        put("Notes", type: "rich_text", Self.richText(record.notes))
        if let url = record.thingsURL {
            put("Things task", type: "url", ["url": url])
        }

        let body: [String: Any] = [
            "parent": ["type": "data_source_id", "data_source_id": schema.dataSourceID],
            "properties": properties,
        ]
        let page = try await send("POST", "/pages", body: body)
        guard let id = page["id"] as? String else { throw HubNotionError.unexpected("No page id returned.") }
        return id
    }

    private static func richText(_ text: String) -> [String: Any] {
        ["rich_text": text.isEmpty ? [] : [["text": ["content": String(text.prefix(1900))]]]]
    }

    private func send(_ method: String, _ path: String, body: [String: Any]? = nil) async throws -> [String: Any] {
        guard let token = HubKeychain.get(Self.tokenAccount) else { throw HubNotionError.missingToken }
        var request = URLRequest(url: URL(string: "https://api.notion.com/v1" + path)!)
        request.httpMethod = method
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue(Self.version, forHTTPHeaderField: "Notion-Version")
        if let body {
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        guard (200..<300).contains(status) else {
            throw HubNotionError.http(status, json["message"] as? String ?? "")
        }
        return json
    }

    private func saveQueue() {
        if let data = try? JSONEncoder().encode(queue) {
            UserDefaults.standard.set(data, forKey: Self.queueKey)
        }
    }
}

enum HubNotionError: LocalizedError {
    case missingToken
    case missingDatabase
    case http(Int, String)
    case unexpected(String)

    var errorDescription: String? {
        switch self {
        case .missingToken: return "Add your Notion integration token in Settings → Notch Hub."
        case .missingDatabase: return "Paste the Focus Log database link in Settings → Notch Hub."
        case .http(401, _): return "Notion rejected the token (401)."
        case .http(404, _): return "Notion can't see the database (404). Share it with your integration: ••• → Connections."
        case .http(let code, let message): return "Notion error \(code). \(message)"
        case .unexpected(let text): return text
        }
    }
}
