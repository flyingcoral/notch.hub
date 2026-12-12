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
            HubSpotifySettingsSection()
            HubFocusSettingsSection()
            HubNotionSettingsSection()
            HubMeetingSettingsSection()
            HubPrivacySettingsSection()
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

struct HubFocusSettingsSection: View {
    @AppStorage(HubFocusTimer.customEnabledKey) private var customEnabled = false
    @AppStorage(HubFocusTimer.customWorkKey) private var work = 40
    @AppStorage(HubFocusTimer.customShortKey) private var shortBreak = 8
    @AppStorage(HubFocusTimer.customLongKey) private var longBreak = 15
    @AppStorage(HubFocusTimer.customAfterKey) private var after = 3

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
        } header: {
            Text("Focus")
        } footer: {
            Text("Sprint 25/5 and Deep 50/10 are always there. The custom profile shows up as a third button.")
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

    var body: some View {
        Section {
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
            Text("All-day and declined events are always skipped. Titles are comma-separated and match the start of the event title. Granola opens a new note; Wispr Flow has no new-note link, so it is just opened.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
