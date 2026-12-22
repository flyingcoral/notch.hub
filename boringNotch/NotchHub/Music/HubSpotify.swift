//
//  HubSpotify.swift
//  boringNotch
//
//  NotchHub: state behind the heart, repeat and playlist buttons (brief 6.1).
//  The current track comes from Spotify's local "PlaybackStateChanged" notification;
//  heart / repeat / add-to-playlist go through the Web API.
//

import AppKit
import Combine
import Foundation

@MainActor
final class HubSpotify: ObservableObject {
    static let shared = HubSpotify()
    static let maxPinned = 3

    private static let pinnedKey = "hub.spotify.pinnedPlaylists"
    private static let playlistCacheKey = "hub.spotify.playlistCache"

    @Published private(set) var trackURI: String?
    @Published private(set) var isLiked = false
    @Published private(set) var repeatState: HubRepeatState = .off
    @Published private(set) var playlists: [HubPlaylist] = []
    @Published private(set) var addedTo: Set<String> = []
    @Published private(set) var pinnedIDs: [String] = []
    @Published private(set) var isLoadingPlaylists = false
    @Published var message: String?

    private let auth = SpotifyAuth.shared
    private var observer: NSObjectProtocol?
    private var cancellables: Set<AnyCancellable> = []
    private var messageTask: Task<Void, Never>?

    var isConnected: Bool { auth.isConnected }

    var pinnedPlaylists: [HubPlaylist] {
        pinnedIDs.compactMap { id in playlists.first { $0.id == id } }
    }

    var addablePlaylists: [HubPlaylist] {
        playlists.filter(\.canAdd).sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private init() {
        pinnedIDs = UserDefaults.standard.stringArray(forKey: Self.pinnedKey) ?? []
        if let data = UserDefaults.standard.data(forKey: Self.playlistCacheKey),
           let cached = try? JSONDecoder().decode([HubPlaylist].self, from: data) {
            playlists = cached
        }

        observer = DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name("com.spotify.client.PlaybackStateChanged"),
            object: nil,
            queue: .main
        ) { [weak self] note in
            let trackID = note.userInfo?["Track ID"] as? String
            Task { @MainActor in self?.trackChanged(trackID) }
        }

        // Re-sync when the login state flips.
        auth.$isConnected
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] connected in
                guard connected else { return }
                Task { @MainActor in await self?.refreshAll() }
            }
            .store(in: &cancellables)

        Task { await refreshAll() }
    }

    // MARK: Refresh

    func refreshAll() async {
        guard auth.isConnected else { return }
        await refreshPlayer()
        if playlists.isEmpty { await loadPlaylists() }
    }

    /// Reads repeat state and current track from the Web API.
    func refreshPlayer() async {
        guard auth.isConnected else { return }
        do {
            let player = try await SpotifyWebAPI.playerState()
            repeatState = await Self.mergedRepeat(web: player?.repeatState)
            if let player {
                if let uri = player.trackURI, uri != trackURI {
                    trackChanged(uri)
                } else {
                    await refreshLiked()
                }
            }
        } catch {
            show(error)
        }
    }

    func loadPlaylists() async {
        guard auth.isConnected, !isLoadingPlaylists else { return }
        isLoadingPlaylists = true
        defer { isLoadingPlaylists = false }
        do {
            playlists = try await SpotifyWebAPI.myPlaylists()
            if let data = try? JSONEncoder().encode(playlists) {
                UserDefaults.standard.set(data, forKey: Self.playlistCacheKey)
            }
        } catch {
            show(error)
        }
    }

    private func trackChanged(_ uri: String?) {
        guard let uri, uri.hasPrefix("spotify:track:") else {
            // Ads, podcasts or nothing: no heart / add.
            if uri != trackURI { trackURI = nil; isLiked = false; addedTo = [] }
            return
        }
        guard uri != trackURI else { return }
        trackURI = uri
        isLiked = false
        addedTo = []
        Task { await refreshLiked() }
    }

    private func refreshLiked() async {
        guard auth.isConnected, let uri = trackURI else { return }
        do {
            let saved = try await SpotifyWebAPI.isSaved(uri)
            if uri == trackURI { isLiked = saved }
        } catch {
            show(error)
        }
    }

    // MARK: Actions

    func toggleLike() {
        setLiked(!isLiked)
    }

    func setLiked(_ liked: Bool) {
        guard ensureReady(), let uri = trackURI else { return }
        let previous = isLiked
        isLiked = liked
        Task {
            do {
                try await SpotifyWebAPI.setSaved(uri, saved: liked)
            } catch {
                if uri == trackURI { isLiked = previous }
                show(error)
            }
        }
    }

    func cycleRepeat() {
        guard ensureReady(needsTrack: false) else { return }
        let previous = repeatState
        let next = previous.next
        repeatState = next
        Task {
            if await Self.setRepeat(next) {
                // Off / All: read the app's switch back, so the button never shows a state Spotify isn't in.
                guard next != .track, Self.spotifyAppRunning else { return }
                try? await Task.sleep(for: .milliseconds(500))
                let actual = await Self.mergedRepeat(web: nil)
                guard actual != next else { return }
                repeatState = actual
                flash("Spotify didn't change repeat. Try again in a moment.")
            } else {
                repeatState = previous
                flash(next == .track ? "Repeat one needs Spotify playing. Press play, then try again."
                                     : "Couldn't reach Spotify. Is the app open?")
            }
        }
    }

    /// Off and All go straight to the Spotify app on this Mac (works playing or paused, no
    /// Spotify Connect needed). Repeat one only exists in the Web API.
    private static func setRepeat(_ next: HubRepeatState) async -> Bool {
        if next != .track, spotifyAppRunning {
            let script = "tell application \"Spotify\" to set repeating to \(next == .off ? "false" : "true")"
            if (try? await AppleScriptHelper.executeVoid(script)) != nil { return true }
        }
        if (try? await SpotifyWebAPI.setRepeat(next)) != nil { return true }
        if let device = try? await SpotifyWebAPI.thisComputerDeviceID(),
           (try? await SpotifyWebAPI.setRepeat(next, deviceID: device)) != nil {
            return true
        }
        return false
    }

    /// Asking a closed Spotify over AppleScript would launch it, so check first.
    private static var spotifyAppRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: "com.spotify.client").isEmpty
    }

    /// The app's own on/off switch is the truth for Off vs All; only the Web API knows "one".
    private static func mergedRepeat(web: HubRepeatState?) async -> HubRepeatState {
        guard spotifyAppRunning,
              let on = (try? await AppleScriptHelper.execute("tell application \"Spotify\" to get repeating"))?.booleanValue
        else { return web ?? .off }
        if !on { return .off }
        return web == .track ? .track : .context
    }

    /// Tap a playlist: adds the playing song; tap again (✓) to take it back out.
    func togglePlaylist(_ playlist: HubPlaylist) {
        guard ensureReady(), let uri = trackURI else { return }
        if addedTo.contains(playlist.id) {
            addedTo.remove(playlist.id)
            Task {
                do {
                    try await SpotifyWebAPI.remove(uri, from: playlist.id)
                    flash("Removed from \(playlist.name)")
                } catch {
                    if uri == trackURI { addedTo.insert(playlist.id) }
                    show(error)
                }
            }
        } else {
            addedTo.insert(playlist.id)
            Task {
                do {
                    // Don't add a second copy if it's already there; the ✓ still lets you remove it.
                    if try await SpotifyWebAPI.playlist(playlist.id, contains: uri) {
                        flash("Already in \(playlist.name)")
                    } else {
                        try await SpotifyWebAPI.add(uri, to: playlist.id)
                        flash("Added to \(playlist.name)")
                    }
                } catch {
                    if uri == trackURI { addedTo.remove(playlist.id) }
                    show(error)
                }
            }
        }
    }

    func isPinned(_ playlist: HubPlaylist) -> Bool {
        pinnedIDs.contains(playlist.id)
    }

    func togglePin(_ playlist: HubPlaylist) {
        if let index = pinnedIDs.firstIndex(of: playlist.id) {
            pinnedIDs.remove(at: index)
        } else {
            if pinnedIDs.count >= Self.maxPinned { pinnedIDs.removeFirst() }
            pinnedIDs.append(playlist.id)
        }
        UserDefaults.standard.set(pinnedIDs, forKey: Self.pinnedKey)
    }

    // MARK: Helpers

    private func ensureReady(needsTrack: Bool = true) -> Bool {
        guard auth.isConnected else {
            flash("Connect Spotify in Settings → Notch Hub")
            return false
        }
        if needsTrack && trackURI == nil {
            flash("Play a song in Spotify first")
            return false
        }
        return true
    }

    private func show(_ error: Error) {
        flash(error.localizedDescription)
    }

    private func flash(_ text: String) {
        message = text
        messageTask?.cancel()
        messageTask = Task {
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { message = nil }
        }
    }
}
