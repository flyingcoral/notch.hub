//
//  HubSettingsView.swift
//  boringNotch
//
//  NotchHub: our settings pane (brief 6.9). One section per module; later milestones add theirs.
//

import KeyboardShortcuts
import SwiftUI

struct HubSettingsView: View {
    var body: some View {
        Form {
            HubTabOrderSettingsSection()
            HubSpotifySettingsSection()
            HubFocusSettingsSection()
            HubNotionSettingsSection()
            HubMeetingSettingsSection()
            HubPrivacySettingsSection()
            HubClipboardSettingsSection()
        }
        .formStyle(.grouped)
        .navigationTitle("Notch Hub")
    }
}

struct HubSpotifySettingsSection: View {
    @AppStorage(SpotifyAuth.clientIDKey) private var clientID = ""
    @ObservedObject private var auth = SpotifyAuth.shared

    var body: some View {
        Section {
            TextField("Client ID", text: $clientID, prompt: Text("From developer.spotify.com → your app"))
                .textFieldStyle(.roundedBorder)
            HStack {
                if auth.isConnected {
                    Label("Connected", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(HubTheme.music)
                    Spacer()
                    Button("Disconnect") { auth.disconnect() }
                } else {
                    Label("Not connected", systemImage: "xmark.circle")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Connect Spotify") { auth.connect() }
                        .disabled(clientID.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            if let error = auth.lastError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
            if auth.isConnected {
                HubHomePlaylistsPicker()
            }
        } header: {
            Text("Spotify")
        } footer: {
            Text("Needed for heart, add to playlist and repeat-one. In your Spotify app's settings add the redirect URI \(SpotifyAuth.redirectURI) and tick Web API. Playback controls work without this.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        }
    }
}

/// Pick the playlists shown as one-tap "add this song" pills on Home (same as 📌 in the Music tab).
struct HubHomePlaylistsPicker: View {
    @ObservedObject private var spotify = HubSpotify.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Add-to playlists on Home (up to \(HubSpotify.maxPinned))")
                Spacer()
                if spotify.isLoadingPlaylists {
                    ProgressView().controlSize(.small)
                } else {
                    Button("Reload") { Task { await spotify.loadPlaylists() } }
                        .buttonStyle(.borderless)
                }
            }
            if spotify.addablePlaylists.isEmpty && !spotify.isLoadingPlaylists {
                Text("No playlists you can add to yet. Click Reload.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(spotify.addablePlaylists) { playlist in
                        Toggle(playlist.name, isOn: Binding(
                            get: { spotify.isPinned(playlist) },
                            set: { _ in spotify.togglePin(playlist) }
                        ))
                        .toggleStyle(.checkbox)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 160)
        }
        .task {
            if spotify.playlists.isEmpty { await spotify.loadPlaylists() }
        }
    }
}

struct HubFocusSettingsSection: View {
    @AppStorage(HubFocusTimer.customEnabledKey) private var customEnabled = false
    @AppStorage(HubFocusTimer.customWorkKey) private var work = 40
    @AppStorage(HubFocusTimer.customShortKey) private var shortBreak = 8
    @AppStorage(HubFocusTimer.customLongKey) private var longBreak = 15
    @AppStorage(HubFocusTimer.customAfterKey) private var after = 3
    @AppStorage(HubFocusTimer.planAskKey) private var planAsk = true
    @AppStorage(HubFocusTimer.pingKey) private var ping = true
    @AppStorage(HubFocusTimer.pingAllKey) private var pingAll = false
    @AppStorage(HubFocusTimer.planCalendarKey) private var planCalendar = HubFocusTimer.defaultPlanCalendar

    var body: some View {
        Section {
            KeyboardShortcuts.Recorder("Start / pause focus", name: .hubFocusToggle)
            Toggle("Custom profile", isOn: $customEnabled)
            if customEnabled {
                Stepper("Work: \(work) min", value: $work, in: 5...180, step: 5)
                Stepper("Short break: \(shortBreak) min", value: $shortBreak, in: 1...60)
                Stepper("Long break: \(longBreak) min", value: $longBreak, in: 1...90)
                Stepper("Long break after \(after) sessions", value: $after, in: 1...10)
            }
            Toggle("Ask to start when a block on my plan calendar begins", isOn: $planAsk)
            TextField("Plan calendar", text: $planCalendar, prompt: Text(HubFocusTimer.defaultPlanCalendar))
            Toggle("Ping when an event starts", isOn: $ping)
            Picker("Ping for", selection: $pingAll) {
                Text("Plan calendar only").tag(false)
                Text("Every timed event").tag(true)
            }
            .disabled(!ping)
        } header: {
            Text("Focus")
        } footer: {
            Text("Sprint 25/5 and Deep 50/10 are always there. The custom profile shows up as a third button. Blocks on the plan calendar get a ▶ Focus button in the Calendar tab and run as back-to-back rounds.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

struct HubNotionSettingsSection: View {
    @AppStorage(HubNotion.databaseKey) private var database = ""
    @ObservedObject private var notion = HubNotion.shared
    @State private var token = ""
    @State private var testing = false

    var body: some View {
        Section {
            HStack {
                SecureField("Integration token", text: $token, prompt: Text(notion.hasToken ? "Saved in Keychain (paste to replace)" : "ntn_…"))
                    .textFieldStyle(.roundedBorder)
                Button("Save") {
                    notion.setToken(token)
                    token = ""
                }
                .disabled(token.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            TextField("Focus Log database link", text: $database, prompt: Text("https://www.notion.so/…"))
                .textFieldStyle(.roundedBorder)
                .onChange(of: database) { notion.databaseChanged() }
            HStack {
                Button(testing ? "Testing…" : "Test connection") {
                    testing = true
                    Task {
                        await notion.testConnection()
                        testing = false
                    }
                }
                .disabled(testing || !notion.hasToken || HubNotion.databaseID(from: database) == nil)
                Spacer()
                if notion.pendingCount > 0 {
                    Text("\(notion.pendingCount) session(s) waiting to sync")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if let status = notion.status {
                Text(status).font(.caption).foregroundStyle(.green)
            }
            if let error = notion.lastError {
                Text(error).font(.caption).foregroundStyle(.red)
            }
        } header: {
            Text("Notion (Focus Log)")
        } footer: {
            Text("Create an internal integration at notion.so/profile/integrations, copy its token, then share the Focus Log database with it (••• → Connections). Columns: Title, Profile, Category, Date, Planned min, Actual min, Outcome, Notes, Things task.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        }
    }
}

struct HubMeetingSettingsSection: View {
    @AppStorage(HubMeetings.ignoreTitlesKey) private var ignoreTitles = HubMeetings.defaultIgnoreTitles
    @AppStorage(HubMeetings.notesAppKey) private var notesApp = HubNotesApp.granola.rawValue
    @AppStorage(hubHomeCalendarKey) private var homeCalendar = true

    var body: some View {
        Section {
            Picker("Home shows", selection: $homeCalendar) {
                Text("Month calendar").tag(true)
                Text("Things Today").tag(false)
            }
            Picker("Notes app for Join + Notes", selection: $notesApp) {
                ForEach(HubNotesApp.allCases) { app in
                    Text(app.rawValue).tag(app.rawValue)
                }
            }
            TextField("Ignore events titled", text: $ignoreTitles, prompt: Text("Focus, Hold"))
                .textFieldStyle(.roundedBorder)
                .onSubmit { Task { await HubMeetings.shared.reload() } }
        } header: {
            Text("Meetings")
        } footer: {
            Text("Calendar weeks start on the first day set in System Settings > General > Language & Region. All-day and declined events are always skipped. Titles are comma-separated and match the start of the event title. Granola opens a new note; Wispr Flow has no new-note link, so it is just opened.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

struct HubClipboardSettingsSection: View {
    @AppStorage(HubClipboard.excludedAppsKey) private var excluded = ""
    @AppStorage(HubClipboard.pasteIntoAppKey) private var pasteIntoApp = false
    @AppStorage(HubClipboard.maxItemsKey) private var maxItems = 200
    @AppStorage(HubClipboard.maxDaysKey) private var maxDays = 30
    @State private var confirmClear = false

    var body: some View {
        Section {
            KeyboardShortcuts.Recorder("Open Clipboard", name: .hubClipboard)
            Stepper("Keep the last \(maxItems) items", value: $maxItems, in: 50...1000, step: 50)
            Stepper("Keep items for \(maxDays) days", value: $maxDays, in: 1...365)
            TextField("Never save from these apps (bundle IDs, comma-separated)", text: $excluded,
                      prompt: Text("e.g. com.yourbank.app, com.1password.1password"))
                .textFieldStyle(.roundedBorder)
            Toggle("Paste into the app I was in (needs Accessibility)", isOn: $pasteIntoApp)
                .onChange(of: pasteIntoApp) {
                    if pasteIntoApp && !HubClipboard.accessibilityTrusted { HubClipboard.requestAccessibility() }
                }
            Button("Clear history (keeps pins)", role: .destructive) { confirmClear = true }
                .confirmationDialog("Clear clipboard history? Pinned items stay.", isPresented: $confirmClear) {
                    Button("Clear", role: .destructive) { HubClipboard.shared.clearUnpinned() }
                }
        } header: {
            Text("Clipboard")
        } footer: {
            Text("Stored only on this Mac. Items that password managers mark as concealed are never saved. Pinned items are kept forever.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: - Tab order

struct HubTabOrderSettingsSection: View {
    @AppStorage(hubTabOrderKey) private var tabOrder = ""
    @AppStorage(hubNavBottomKey) private var navBottom = true
    @AppStorage(hubNavNamesKey) private var navNames = false
    @AppStorage(hubTabHiddenKey) private var hiddenTabs = hubDefaultHiddenTabs

    var body: some View {
        Section {
            Picker("Tab bar", selection: $navBottom) {
                Text("Under the notch").tag(true)
                Text("Top row").tag(false)
            }
            Toggle("Show tab names", isOn: $navNames)
                .disabled(!navBottom)
            List {
                ForEach(orderedTabs(tabOrder)) { tab in
                    HStack(spacing: 8) {
                        Image(systemName: "line.3.horizontal")
                            .foregroundStyle(.tertiary)
                        Toggle("", isOn: shownBinding(tab))
                            .labelsHidden()
                            .toggleStyle(.checkbox)
                            .disabled(tab.view == .home)
                            .help(tab.view == .home ? "Home is always shown" : "Show in the tab bar")
                        Image(systemName: tab.icon)
                            .frame(width: 18)
                        Text(tab.label)
                            .foregroundStyle(isHidden(tab) ? .secondary : .primary)
                        Spacer()
                        Button { move(tab, by: -1) } label: { Image(systemName: "chevron.up") }
                            .buttonStyle(.borderless)
                            .disabled(orderedTabs(tabOrder).first?.id == tab.id)
                        Button { move(tab, by: 1) } label: { Image(systemName: "chevron.down") }
                            .buttonStyle(.borderless)
                            .disabled(orderedTabs(tabOrder).last?.id == tab.id)
                    }
                }
                .onMove { from, to in
                    var labels = orderedTabs(tabOrder).map(\.label)
                    labels.move(fromOffsets: from, toOffset: to)
                    tabOrder = labels.joined(separator: ",")
                }
            }
            .frame(height: CGFloat(defaultTabs.count) * 28 + 8)
            Button("Reset to default order") { tabOrder = "" }
                .disabled(tabOrder.isEmpty)
        } header: {
            Text("Tabs")
        } footer: {
            Text("Tick the tabs to show in the bar; drag a row or use the arrows to reorder. Tab/Shift+Tab and the number keys follow the shown tabs; a sideways swipe moves the month calendar instead of switching tabs. Hidden tabs still open from their shortcuts: dragging a file opens Tray, ⌥⌘V opens Clipboard.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func isHidden(_ tab: TabModel) -> Bool {
        tab.view != .home && hiddenTabs.split(separator: ",").contains { String($0) == tab.label }
    }

    private func shownBinding(_ tab: TabModel) -> Binding<Bool> {
        Binding(
            get: { !isHidden(tab) },
            set: { shown in
                var labels = hiddenTabs.split(separator: ",").map { String($0) }.filter { $0 != tab.label }
                if !shown { labels.append(tab.label) }
                hiddenTabs = labels.joined(separator: ",")
            }
        )
    }

    private func move(_ tab: TabModel, by offset: Int) {
        var labels = orderedTabs(tabOrder).map(\.label)
        guard let index = labels.firstIndex(of: tab.label) else { return }
        let target = index + offset
        guard labels.indices.contains(target) else { return }
        labels.swapAt(index, target)
        tabOrder = labels.joined(separator: ",")
    }
}
