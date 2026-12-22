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
            if let player = try await SpotifyWebAPI.playerState() {
                repeatState = player.repeatState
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
            do {
                try await SpotifyWebAPI.setRepeat(next)
            } catch SpotifyError.http(404, _) {
                // Paused for a while: Spotify has no active player. Aim at this Mac's Spotify
                // app directly, then fall back to the app's own repeat switch (on/off only).
                if await setRepeatWhileIdle(next) { return }
                repeatState = previous
                flash(next == .track ? "Repeat one needs Spotify playing. Press play, then try again."
                                     : "Spotify has no active player. Press play, then try again.")
            } catch {
                repeatState = previous
                show(error)
            }
        }
    }

    private func setRepeatWhileIdle(_ next: HubRepeatState) async -> Bool {
        if let device = try? await SpotifyWebAPI.thisComputerDeviceID(),
           (try? await SpotifyWebAPI.setRepeat(next, deviceID: device)) != nil {
            return true
        }
        guard next != .track else { return false }
        let script = "tell application \"Spotify\" to set repeating to \(next == .off ? "false" : "true")"
        return (try? await AppleScriptHelper.executeVoid(script)) != nil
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
