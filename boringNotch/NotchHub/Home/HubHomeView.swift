//
//  HubHomeView.swift
//  boringNotch
//
//  NotchHub: the expanded Home row — Music · Focus · Calendar (or Things Today) · Next meeting.
//  Matches the "Expanded notch — Home" artboard in the mockup (docs/DESIGN.md).
//  M1: music pane uses real Spotify/now-playing data; the rest is sample data.
//

import SwiftUI

struct HubHomeView: View {
    @AppStorage(hubHomeCalendarKey) private var homeCalendar = true

    var body: some View {
        HStack(alignment: .top, spacing: HubTheme.paneSpacing) {
            HubMusicPane()
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .hubOpensTab(.music)
            HubPaneDivider()
            HubFocusPane()
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .hubOpensTab(.focus)
            HubPaneDivider()
            if homeCalendar {
                HubCalendarPane() // NotchHub: browsable month (Meetings/HubMonthGrid.swift)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .hubOpensTab(.calendar)
            } else {
                HubTodayPane()
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .hubOpensTab(.today)
            }
            HubPaneDivider()
            HubMeetingPane()
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .hubOpensTab(tabs.contains { $0.view == .calendar } ? .calendar : .focus) // Focus lists upcoming blocks when Calendar is hidden
        }
        .padding(.horizontal, 6)
        .padding(.top, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

// MARK: - Open the full tab

extension View {
    /// A click on a Home pane's empty space or heading opens that pane's full tab.
    /// Buttons inside the pane (play, heart, tick, Join…) keep their own action.
    func hubOpensTab(_ view: NotchViews) -> some View {
        contentShape(Rectangle())
            .onTapGesture { HubTabs.open(view) }
            .help("Click to open the full tab")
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
                Text(spotify.isConnected ? "Pick up to 3 playlists in Settings → Notch Hub → Spotify" : "Connect Spotify in Settings → Notch Hub")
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
