//
//  HubMusicView.swift
//  boringNotch
//
//  NotchHub: the Music tab (brief section 5): the upstream player with lyrics on the left,
//  heart / repeat and every playlist you can add to on the right. Pin up to 3 for Home.
//

import SwiftUI

struct HubMusicView: View {
    let albumArtNamespace: Namespace.ID
    @ObservedObject var spotify = HubSpotify.shared

    var body: some View {
        HStack(alignment: .top, spacing: HubTheme.paneSpacing) {
            NotchHomeView(albumArtNamespace: albumArtNamespace)
                .frame(width: 560)
            HubPaneDivider()
            playlistColumn
                .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .padding(.horizontal, 6)
        .padding(.top, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .task {
            await spotify.refreshPlayer()
            if spotify.playlists.isEmpty { await spotify.loadPlaylists() }
        }
    }

    private var playlistColumn: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                HubHeartButton()
                HubRepeatButton()
                Spacer()
                Button {
                    Task { await spotify.loadPlaylists() }
                } label: {
                    Image(systemName: spotify.isLoadingPlaylists ? "hourglass" : "arrow.clockwise")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(HubTheme.textTertiary)
                        .frame(width: 26, height: 26)
                        .background(RoundedRectangle(cornerRadius: 8).fill(HubTheme.surface2))
                }
                .buttonStyle(.plain)
                .help("Reload playlists")
            }

            HStack {
                HubPaneLabel(text: "Add to playlist")
                Spacer()
                Text("📌 = on Home")
                    .font(.system(size: 9))
                    .foregroundStyle(HubTheme.textTertiary)
            }

            if let message = spotify.message {
                Text(message)
                    .font(.system(size: 10))
                    .foregroundStyle(HubTheme.textTertiary)
                    .lineLimit(2)
            }

            if !spotify.isConnected {
                Text("Connect Spotify in Settings → Notch Hub to like songs and add them to playlists.")
                    .font(.system(size: 11))
                    .foregroundStyle(HubTheme.textTertiary)
                Button("Open Settings") { SettingsWindowController.shared.showWindow() }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(HubTheme.music)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(spotify.addablePlaylists) { playlist in
                            playlistRow(playlist)
                        }
                    }
                }
            }
        }
    }

    private func playlistRow(_ playlist: HubPlaylist) -> some View {
        let added = spotify.addedTo.contains(playlist.id)
        let pinned = spotify.isPinned(playlist)
        return HStack(spacing: 8) {
            Button {
                spotify.togglePlaylist(playlist)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: added ? "checkmark.circle.fill" : "plus.circle")
                        .font(.system(size: 13))
                        .foregroundStyle(added ? HubTheme.music : HubTheme.textSecondary)
                    Text(playlist.name)
                        .font(.system(size: 12))
                        .foregroundStyle(HubTheme.textPrimary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                spotify.togglePin(playlist)
            } label: {
                Image(systemName: pinned ? "pin.fill" : "pin")
                    .font(.system(size: 10))
                    .foregroundStyle(pinned ? HubTheme.music : HubTheme.textTertiary)
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(pinned ? "Unpin from Home" : "Pin to Home (max \(HubSpotify.maxPinned))")
        }
        .frame(height: HubTheme.rowHeight)
    }
}

/// Heart → Liked Songs. Filled and green when the song is saved.
struct HubHeartButton: View {
    @ObservedObject var spotify = HubSpotify.shared

    var body: some View {
        Button {
            spotify.toggleLike()
        } label: {
            Image(systemName: spotify.isLiked ? "heart.fill" : "heart")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(spotify.isLiked ? HubTheme.music : HubTheme.textPrimary)
                .frame(width: 30, height: 26)
                .background(RoundedRectangle(cornerRadius: 8).fill(HubTheme.surface2))
        }
        .buttonStyle(.plain)
        .help(spotify.isLiked ? "Remove from Liked Songs" : "Add to Liked Songs")
    }
}

/// Repeat: off → all (playlist/album) → one song.
struct HubRepeatButton: View {
    @ObservedObject var spotify = HubSpotify.shared

    var body: some View {
        Button {
            spotify.cycleRepeat()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: spotify.repeatState == .track ? "repeat.1" : "repeat")
                Text(spotify.repeatState.label)
            }
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(spotify.repeatState == .off ? HubTheme.textTertiary : HubTheme.music)
            .padding(.horizontal, 8)
            .frame(height: 26)
            .background(RoundedRectangle(cornerRadius: 8).fill(HubTheme.surface2))
            .opacity(spotify.repeatAllowed ? 1 : 0.4)
        }
        .buttonStyle(.plain)
        .accessibilityValue(spotify.repeatState.label)
        .help(spotify.repeatAllowed ? "Repeat: off → all → one song"
                                    : "Spotify doesn't allow repeat for what's playing now")
    }
}
