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
import OSLog

@MainActor
final class HubSpotify: ObservableObject {
    static let shared = HubSpotify()
    static let maxPinned = 3

    private static let pinnedKey = "hub.spotify.pinnedPlaylists"
    private static let playlistCacheKey = "hub.spotify.playlistCache"

    @Published private(set) var trackURI: String?
    @Published private(set) var isLiked = false
    @Published private(set) var repeatState: HubRepeatState = .off
    /// False when the Web API refuses repeat for what's playing; then the button uses Spotify's own menu.
    @Published private(set) var repeatAllowed = true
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
                repeatAllowed = player.repeatAllowed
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
            // Spotify's AppleScript ignores "set repeating" (checked on 1.3.14). The Web API works for
            // most playback but refuses some playlists (403, repeat "disallowed") that the app itself
            // can repeat. For those, press the app's own Playback → Repeat menu item instead.
            var viaMenu = !repeatAllowed
            if !viaMenu {
                do {
                    try await Self.setRepeat(next)
                } catch SpotifyError.http(403, let body) {
                    let why = await SpotifyWebAPI.playerDiagnosis()
                    Self.log.error("repeat \(next.rawValue, privacy: .public) refused (403 \(body, privacy: .public)); \(why.summary, privacy: .public)")
                    if why.smartShuffle {
                        repeatState = previous
                        flash("Spotify doesn't allow repeat while Smart Shuffle is on.")
                        return
                    }
                    repeatAllowed = false
                    viaMenu = true
                } catch {
                    Self.log.error("repeat \(next.rawValue, privacy: .public) failed: \(String(describing: error), privacy: .public)")
                    repeatState = previous
                    show(error)
                    return
                }
            }
            if viaMenu {
                let pressed = await XPCHelperClient.shared.pressMenuItem(bundleID: "com.spotify.client", menu: "Playback", item: "Repeat")
                Self.log.info("repeat via Spotify menu: \(pressed ? "pressed" : "not found", privacy: .public)")
                guard pressed else {
                    repeatState = previous
                    flash("Couldn't press Spotify's Repeat. Is Spotify open?")
                    return
                }
            }
            // Read it back, so the button only ever shows what Spotify is really doing.
            try? await Task.sleep(for: .milliseconds(700))
            let actual = try? await SpotifyWebAPI.playerState()?.repeatState
            Self.log.info("repeat wanted \(next.rawValue, privacy: .public), Spotify reports \(actual?.rawValue ?? "no player", privacy: .public)")
            guard let actual else { return }
            repeatState = actual
            // The menu cycles Spotify's own order, so only a direct Web API change can miss.
            if actual != next && !viaMenu { flash("Spotify didn't take that. Try again in a moment.") }
        }
    }

    private static let log = Logger(subsystem: "com.flyingcoral.notchhub", category: "spotify")

    /// The active player first; when Spotify has gone idle (404), aim at this Mac's Spotify app.
    private static func setRepeat(_ next: HubRepeatState) async throws {
        do {
            try await SpotifyWebAPI.setRepeat(next)
        } catch SpotifyError.http(404, _) {
            guard let device = try await SpotifyWebAPI.thisComputerDeviceID() else {
                throw SpotifyError.http(404, "")
            }
            try await SpotifyWebAPI.setRepeat(next, deviceID: device)
        }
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
