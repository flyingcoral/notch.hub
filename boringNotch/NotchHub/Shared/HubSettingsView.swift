//
//  HubSettingsView.swift
//  boringNotch
//
//  NotchHub: our settings pane (brief 6.9). One section per module; later milestones add theirs.
//

import SwiftUI

struct HubSettingsView: View {
    var body: some View {
        Form {
            HubSpotifySettingsSection()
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
