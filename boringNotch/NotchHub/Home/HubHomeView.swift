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
    @State private var liked = false
    @State private var repeatMode = 0
    @State private var addedTo: Set<String> = []

    private let repeatLabels = ["Off", "All", "One"]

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
                Button {
                    liked.toggle() // M2: Spotify "Liked Songs" via Web API
                } label: {
                    Image(systemName: liked ? "heart.fill" : "heart")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(liked ? HubTheme.music : HubTheme.textPrimary)
                        .frame(width: 30, height: 26)
                        .background(RoundedRectangle(cornerRadius: 8).fill(HubTheme.surface2))
                }
                .buttonStyle(.plain)
                .help(liked ? "In Liked Songs" : "Add to Liked Songs")

                Button {
                    repeatMode = (repeatMode + 1) % repeatLabels.count // M2: Spotify repeat off/context/track
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: repeatMode == 2 ? "repeat.1" : "repeat")
                        Text(repeatLabels[repeatMode])
                    }
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(repeatMode == 0 ? HubTheme.textTertiary : HubTheme.music)
                    .padding(.horizontal, 8)
                    .frame(height: 26)
                    .background(RoundedRectangle(cornerRadius: 8).fill(HubTheme.surface2))
                }
                .buttonStyle(.plain)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    ForEach(HubSampleData.pinnedPlaylists, id: \.self) { name in
                        HubPill(
                            label: addedTo.contains(name) ? "✓ \(name)" : name,
                            selected: addedTo.contains(name),
                            selectedFill: HubTheme.music
                        ) {
                            if addedTo.contains(name) { addedTo.remove(name) } else { addedTo.insert(name) }
                        }
                    }
                }
            }
        }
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

struct HubFocusPane: View {
    @State private var profile: FocusProfile = .deep
    @State private var category: FocusCategory = FocusCategory.defaults[0]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                ForEach(FocusProfile.defaults) { option in
                    HubPill(label: option.shortLabel, selected: option == profile) {
                        profile = option
                    }
                }
            }

            Text(FocusFormat.clock(TimeInterval(profile.workMinutes * 60)))
                .font(.system(size: 42, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(category.color)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    ForEach(FocusCategory.defaults) { option in
                        HubPill(label: option.name, selected: option == category, dotColor: option.color) {
                            category = option
                        }
                    }
                }
            }

            Button {
                // M4: start the timer and log to Notion
            } label: {
                Text("Start focus")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Color.black)
                    .padding(.horizontal, 14)
                    .frame(height: 28)
                    .background(Capsule().fill(category.color))
            }
            .buttonStyle(.plain)
        }
    }
}

// MARK: - Today

struct HubTodayPane: View {
    @State private var filter = "All"
    @State private var done: Set<Int> = []

    private var visibleTasks: [HubSampleTask] {
        HubSampleData.tasks.filter { filter == "All" || $0.tag == filter }
    }

    private var openCount: Int {
        HubSampleData.tasks.filter { !done.contains($0.id) }.count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                HubPaneLabel(text: "Today · Things")
                Spacer()
                Text("\(openCount) open")
                    .font(.system(size: 10))
                    .foregroundStyle(HubTheme.textTertiary)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    ForEach(HubSampleData.taskTags, id: \.self) { tag in
                        HubPill(label: tag, selected: tag == filter) { filter = tag }
                    }
                }
            }

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(visibleTasks) { task in
                        taskRow(task)
                    }
                }
            }
            .frame(maxHeight: 132)
        }
    }

    private func taskRow(_ task: HubSampleTask) -> some View {
        let isDone = done.contains(task.id)
        return HStack(spacing: 8) {
            Button {
                if isDone { done.remove(task.id) } else { done.insert(task.id) }
            } label: {
                Circle()
                    .strokeBorder(isDone ? HubTheme.textTertiary : HubTheme.textSecondary, lineWidth: 1.5)
                    .background(Circle().fill(isDone ? HubTheme.textTertiary : Color.clear))
                    .frame(width: 14, height: 14)
            }
            .buttonStyle(.plain)

            Text(task.title)
                .font(.system(size: 12))
                .strikethrough(isDone)
                .foregroundStyle(isDone ? HubTheme.textTertiary : HubTheme.textPrimary)
                .lineLimit(1)

            Spacer(minLength: 4)

            Text(task.tag)
                .font(.system(size: 9))
                .foregroundStyle(HubTheme.textTertiary)
        }
        .frame(height: HubTheme.rowHeight)
    }
}

// MARK: - Next meeting

struct HubWeekDay: Identifiable {
    let id: Int
    let letter: String
    let number: Int
    let isToday: Bool
}

struct HubMeetingPane: View {
    private let meeting = HubSampleData.meeting

    private var week: [HubWeekDay] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2 // Monday
        let today = Date()
        guard let interval = calendar.dateInterval(of: .weekOfYear, for: today) else { return [] }
        let formatter = DateFormatter()
        formatter.dateFormat = "EEEEE"
        return (0..<7).compactMap { offset in
            guard let date = calendar.date(byAdding: .day, value: offset, to: interval.start) else { return nil }
            return HubWeekDay(
                id: offset,
                letter: formatter.string(from: date),
                number: calendar.component(.day, from: date),
                isToday: calendar.isDateInToday(date)
            )
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                HubPaneLabel(text: "Next · in \(meeting.minutesAway) min", color: HubTheme.meeting)
                Spacer()
                Button {
                    // M6: Quiet 1h
                } label: {
                    Label("Quiet 1h", systemImage: "moon.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(HubTheme.textSecondary)
                        .padding(.horizontal, 8)
                        .frame(height: 20)
                        .background(Capsule().fill(HubTheme.surface2))
                }
                .buttonStyle(.plain)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(meeting.title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(HubTheme.textPrimary)
                    .lineLimit(1)
                Text("\(meeting.timeRange) · \(meeting.detail)")
                    .font(.system(size: 11))
                    .foregroundStyle(HubTheme.textTertiary)
                    .lineLimit(1)
            }

            HStack(spacing: 6) {
                meetingButton("Join", filled: true)
                meetingButton("Join + Granola", filled: false)
            }

            HStack(spacing: 3) {
                ForEach(week) { day in
                    VStack(spacing: 1) {
                        Text(day.letter)
                            .font(.system(size: 8))
                            .foregroundStyle(HubTheme.textTertiary)
                        Text("\(day.number)")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(day.isToday ? Color.white : HubTheme.textSecondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 7)
                            .fill(day.isToday ? HubTheme.meeting : Color.clear)
                    )
                }
            }
        }
    }

    private func meetingButton(_ title: String, filled: Bool) -> some View {
        Button {
            // M5: open the video link (and Granola)
        } label: {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.white)
                .padding(.horizontal, 12)
                .frame(height: 26)
                .background(Capsule().fill(filled ? HubTheme.meeting : Color.clear))
                .overlay(Capsule().strokeBorder(filled ? Color.clear : HubTheme.surface3, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}
