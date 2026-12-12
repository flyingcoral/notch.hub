//
//  HubHomeView.swift
//  boringNotch
//
//  NotchHub: the expanded Home row — Music · Focus · Today · Next meeting.
//  Matches the "Expanded notch — Home" artboard in the mockup (docs/DESIGN.md).
//  M1: music pane uses real Spotify/now-playing data; the rest is sample data.
//

import SwiftUI

struct HubHomeView: View {
    var body: some View {
        HStack(alignment: .top, spacing: HubTheme.paneSpacing) {
            HubMusicPane()
                .frame(maxWidth: .infinity, alignment: .topLeading)
            HubPaneDivider()
            HubFocusPane()
                .frame(maxWidth: .infinity, alignment: .topLeading)
            HubPaneDivider()
            HubTodayPane()
                .frame(maxWidth: .infinity, alignment: .topLeading)
            HubPaneDivider()
            HubMeetingPane()
                .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .padding(.horizontal, 6)
        .padding(.top, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

// MARK: - Music

struct HubMusicPane: View {
    @ObservedObject var musicManager = MusicManager.shared
    @ObservedObject var spotify = HubSpotify.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(nsImage: musicManager.albumArt)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 56, height: 56)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(musicManager.songTitle)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(HubTheme.textPrimary)
                        .lineLimit(1)
                    Text(musicManager.artistName)
                        .font(.system(size: 11))
                        .foregroundStyle(HubTheme.textTertiary)
                        .lineLimit(1)
                    HStack(spacing: 14) {
                        controlButton("backward.fill") { musicManager.previousTrack() }
                        controlButton(musicManager.isPlaying ? "pause.fill" : "play.fill") { musicManager.togglePlay() }
                        controlButton("forward.fill") { musicManager.nextTrack() }
                    }
                    .padding(.top, 4)
                }
            }

            HStack(spacing: 6) {
                HubHeartButton()
                HubRepeatButton()
            }

            if let message = spotify.message {
                Text(message)
                    .font(.system(size: 10))
                    .foregroundStyle(HubTheme.textTertiary)
                    .lineLimit(2)
            } else if spotify.pinnedPlaylists.isEmpty {
                Text(spotify.isConnected ? "Pin up to 3 playlists in the Music tab" : "Connect Spotify in Settings → Notch Hub")
                    .font(.system(size: 10))
                    .foregroundStyle(HubTheme.textTertiary)
                    .lineLimit(2)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        ForEach(spotify.pinnedPlaylists) { playlist in
                            let added = spotify.addedTo.contains(playlist.id)
                            HubPill(
                                label: added ? "✓ \(playlist.name)" : playlist.name,
                                selected: added,
                                selectedFill: HubTheme.music
                            ) {
                                spotify.add(to: playlist)
                            }
                        }
                    }
                }
            }
        }
        .task { await spotify.refreshPlayer() }
    }

    private func controlButton(_ systemName: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(HubTheme.textPrimary)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Focus

// HubFocusPane lives in NotchHub/Focus/HubFocusViews.swift (M4).

// MARK: - Today

// HubTodayPane lives in NotchHub/Things/HubTodayViews.swift (M3).

// MARK: - Next meeting

// HubMeetingPane lives in NotchHub/Meetings/HubMeetingViews.swift (M5).
