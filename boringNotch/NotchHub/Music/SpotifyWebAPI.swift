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

    static func setRepeat(_ state: HubRepeatState) async throws {
        _ = try await send("PUT", "/me/player/repeat", query: [URLQueryItem(name: "state", value: state.rawValue)])
    }

    /// Current repeat state and track URI, or nil when nothing is playing.
    static func playerState() async throws -> (repeatState: HubRepeatState, trackURI: String?)? {
        let data = try await send("GET", "/me/player")
        guard !data.isEmpty else { return nil }
        struct Player: Decodable {
            struct Item: Decodable { let uri: String? }
            let repeat_state: String?
            let item: Item?
        }
        let player = try JSONDecoder().decode(Player.self, from: data)
        return (HubRepeatState(rawValue: player.repeat_state ?? "off") ?? .off, player.item?.uri)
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
