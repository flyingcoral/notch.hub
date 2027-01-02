//
//  SpotifyWebAPI.swift
//  boringNotch
//
//  NotchHub: the few Spotify Web API calls we need (brief 6.1). Paths follow Spotify's
//  February 2026 migration guide: /me/library replaces /me/tracks, /playlists/{id}/items
//  replaces /playlists/{id}/tracks. Playback controls stay on local AppleScript.
//

import Foundation

enum HubRepeatState: String {
    case off
    case context
    case track

    var next: HubRepeatState {
        switch self {
        case .off: return .context
        case .context: return .track
        case .track: return .off
        }
    }

    var label: String {
        switch self {
        case .off: return "Off"
        case .context: return "All"
        case .track: return "One"
        }
    }
}

struct HubPlaylist: Identifiable, Hashable, Codable {
    let id: String
    let name: String
    let imageURL: String?
    /// Only playlists you own or that are collaborative accept new songs.
    let canAdd: Bool
}

@MainActor
enum SpotifyWebAPI {
    private static let base = "https://api.spotify.com/v1"

    // MARK: Library (heart)

    static func isSaved(_ uri: String) async throws -> Bool {
        let data = try await send("GET", "/me/library/contains", query: [URLQueryItem(name: "uris", value: uri)])
        return (try JSONDecoder().decode([Bool].self, from: data)).first ?? false
    }

    static func setSaved(_ uri: String, saved: Bool) async throws {
        _ = try await send(saved ? "PUT" : "DELETE", "/me/library", query: [URLQueryItem(name: "uris", value: uri)])
    }

    // MARK: Player

    static func setRepeat(_ state: HubRepeatState, deviceID: String? = nil) async throws {
        var query = [URLQueryItem(name: "state", value: state.rawValue)]
        if let deviceID { query.append(URLQueryItem(name: "device_id", value: deviceID)) }
        _ = try await send("PUT", "/me/player/repeat", query: query)
    }

    /// The Spotify app on this Mac as a Connect device (listed even when paused, if the app is open).
    static func thisComputerDeviceID() async throws -> String? {
        struct Devices: Decodable {
            struct Device: Decodable { let id: String?; let type: String?; let name: String?; let is_active: Bool? }
            let devices: [Device]
        }
        let list = try JSONDecoder().decode(Devices.self, from: try await send("GET", "/me/player/devices")).devices
        let host = Host.current().localizedName ?? ""
        let computers = list.filter { $0.type?.lowercased() == "computer" && $0.id != nil }
        return (computers.first { $0.is_active == true }
            ?? computers.first { !host.isEmpty && $0.name == host }
            ?? computers.first)?.id
    }

    /// Current repeat state and track URI, or nil when nothing is playing.
    static func playerState() async throws -> (repeatState: HubRepeatState, trackURI: String?, repeatAllowed: Bool)? {
        let data = try await send("GET", "/me/player")
        guard !data.isEmpty else { return nil }
        struct Player: Decodable {
            struct Item: Decodable { let uri: String? }
            struct Actions: Decodable { let disallows: [String: Bool]? }
            let repeat_state: String?
            let item: Item?
            let actions: Actions?
        }
        let player = try JSONDecoder().decode(Player.self, from: data)
        let blocked = player.actions?.disallows ?? [:]
        let repeatAllowed = blocked["toggling_repeat_context"] != true || blocked["toggling_repeat_track"] != true
        return (HubRepeatState(rawValue: player.repeat_state ?? "off") ?? .off, player.item?.uri, repeatAllowed)
    }

    /// Why Spotify refuses a player command: the raw player facts, for the log and the message.
    static func playerDiagnosis() async -> (summary: String, disallows: Set<String>, smartShuffle: Bool) {
        guard let data = try? await send("GET", "/me/player"), !data.isEmpty,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return ("no player", [], false)
        }
        let device = json["device"] as? [String: Any]
        let context = json["context"] as? [String: Any]
        let disallows = ((json["actions"] as? [String: Any])?["disallows"] as? [String: Any]) ?? [:]
        let blocked = Set(disallows.filter { ($0.value as? Bool) == true }.keys)
        let smart = json["smart_shuffle"] as? Bool ?? false
        let summary = "device=\(device?["name"] ?? "nil") type=\(device?["type"] ?? "nil") active=\(device?["is_active"] ?? "nil") "
            + "restricted=\(device?["is_restricted"] ?? "nil") playing=\(json["is_playing"] ?? "nil") "
            + "context=\(context?["type"] ?? "none") shuffle=\(json["shuffle_state"] ?? "nil") smart_shuffle=\(smart) "
            + "repeat=\(json["repeat_state"] ?? "nil") disallows=\(blocked.sorted())"
        return (summary, blocked, smart)
    }

    // MARK: Playlists

    static func myPlaylists() async throws -> [HubPlaylist] {
        struct Me: Decodable { let id: String }
        struct Page: Decodable {
            struct Item: Decodable {
                struct Owner: Decodable { let id: String? }
                struct Image: Decodable { let url: String? }
                let id: String
                let name: String?
                let owner: Owner?
                let collaborative: Bool?
                let images: [Image]?
            }
            let items: [Item?]
            let next: String?
        }

        let me = try JSONDecoder().decode(Me.self, from: try await send("GET", "/me"))
        var result: [HubPlaylist] = []
        var offset = 0
        while offset < 1000 {
            let data = try await send("GET", "/me/playlists", query: [
                URLQueryItem(name: "limit", value: "50"),
                URLQueryItem(name: "offset", value: String(offset)),
            ])
            let page = try JSONDecoder().decode(Page.self, from: data)
            for case let item? in page.items {
                result.append(HubPlaylist(
                    id: item.id,
                    name: item.name ?? "Untitled",
                    imageURL: item.images?.last?.url,
                    canAdd: item.owner?.id == me.id || (item.collaborative ?? false)
                ))
            }
            guard page.next != nil, !page.items.isEmpty else { break }
            offset += page.items.count
        }
        return result
    }

    static func add(_ uri: String, to playlistID: String) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["uris": [uri]])
        _ = try await send("POST", "/playlists/\(playlistID)/items", body: body)
    }

    /// Removes the song from the playlist (Spotify removes every copy of it).
    static func remove(_ uri: String, from playlistID: String) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["items": [["uri": uri]]])
        _ = try await send("DELETE", "/playlists/\(playlistID)/items", body: body)
    }

    /// Whether the song is already in the playlist (reads up to 2,000 entries).
    static func playlist(_ playlistID: String, contains uri: String) async throws -> Bool {
        struct Page: Decodable {
            struct Entry: Decodable {
                struct Ref: Decodable { let uri: String? }
                let item: Ref?
                let track: Ref?
            }
            let items: [Entry]
            let next: String?
        }
        var offset = 0
        while offset < 2000 {
            let data = try await send("GET", "/playlists/\(playlistID)/items", query: [
                URLQueryItem(name: "fields", value: "items(item(uri),track(uri)),next"),
                URLQueryItem(name: "limit", value: "100"),
                URLQueryItem(name: "offset", value: String(offset)),
            ])
            let page = try JSONDecoder().decode(Page.self, from: data)
            if page.items.contains(where: { ($0.item?.uri ?? $0.track?.uri) == uri }) { return true }
            guard page.next != nil, !page.items.isEmpty else { return false }
            offset += page.items.count
        }
        return false
    }

    // MARK: Transport

    private static func send(_ method: String, _ path: String, query: [URLQueryItem] = [], body: Data? = nil) async throws -> Data {
        var token = try await SpotifyAuth.shared.validAccessToken()
        for attempt in 0..<2 {
            var components = URLComponents(string: base + path)!
            if !query.isEmpty { components.queryItems = query }
            var request = URLRequest(url: components.url!)
            request.httpMethod = method
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            if let body {
                request.httpBody = body
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            }
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 401 && attempt == 0 {
                token = try await SpotifyAuth.shared.validAccessToken(forceRefresh: true)
                continue
            }
            guard (200..<300).contains(status) else {
                throw SpotifyError.http(status, String(data: data, encoding: .utf8) ?? "")
            }
            return status == 204 ? Data() : data
        }
        throw SpotifyError.http(401, "")
    }
}
