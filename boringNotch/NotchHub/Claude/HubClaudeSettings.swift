//
//  HubClaudeSettings.swift
//  boringNotch
//
//  NotchHub: Settings → Notch Hub → Claude.
//

import AppKit
import SwiftUI

struct HubClaudeSettingsSection: View {
    @ObservedObject private var claude = HubClaude.shared
    @AppStorage(HubClaude.enabledKey) private var enabled = true
    @AppStorage(HubClaude.cloudKey) private var cloud = true
    @AppStorage(HubClaude.holdKey) private var hold = HubClaude.defaultHold

    var body: some View {
        Section {
            Toggle("Show Claude notifications", isOn: $enabled)
                .onChange(of: enabled) { claude.applySettings() }

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Local Claude Code hooks")
                    Text(claude.serverError ?? "Listening on 127.0.0.1:\(claude.port)")
                        .font(.caption)
                        .foregroundStyle(claude.serverError == nil ? Color.secondary : Color.red)
                }
                Spacer()
                Button("Add hooks") { claude.installHooks() }
                Button("Remove") { claude.installHooks(remove: true) }
            }
            if let message = claude.hookMessage {
                Text(message).font(.caption).foregroundStyle(.secondary)
            }
            Stepper("Wait for my tap: \(hold) s, then Claude asks itself", value: $hold, in: 15...300, step: 15)

            Toggle("Cloud sessions and projects (reads the Claude app's notifications)", isOn: $cloud)
                .onChange(of: cloud) { claude.applySettings() }
            if cloud {
                HStack {
                    Text(cloudStatusText)
                        .font(.caption)
                        .foregroundStyle(claude.cloudStatus == "ok" ? Color.secondary : Color.orange)
                    Spacer()
                    if claude.cloudStatus != "ok" {
                        Button("Open Full Disk Access") {
                            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                    }
                }
            }

            if !claude.known.isEmpty {
                ForEach(claude.known.keys.sorted { (claude.known[$0] ?? "") < (claude.known[$1] ?? "") }, id: \.self) { key in
                    HStack {
                        Image(systemName: key.hasPrefix("cloud:") ? "cloud" : "laptopcomputer")
                            .foregroundStyle(.secondary)
                        Toggle("Let \(claude.known[key] ?? key) through during focus", isOn: Binding(
                            get: { claude.allowed.contains(key) },
                            set: { claude.setAllowed(key, $0) }
                        ))
                        Button {
                            claude.forgetProject(key)
                        } label: { Image(systemName: "trash") }
                        .buttonStyle(.borderless)
                        .help("Forget this project")
                    }
                }
            }
        } header: {
            Text("Claude")
        } footer: {
            Text("Add hooks writes Notch Hub's hooks into ~/.claude/settings.json (a backup is kept next to it). Permission prompts wait for your Allow or Deny in the notch, unless you're already in a terminal or the Claude app. For cloud work, give Notch Hub Full Disk Access, and in System Settings → Notifications → Claude set the alert style to None so only the notch shows them. Cloud items can only be opened, not answered. After changing the wait, press Add hooks again.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var cloudStatusText: String {
        switch claude.cloudStatus {
        case "ok": return "Reading the Claude app's notifications."
        case "noAccess": return "Needs Full Disk Access: add Notch Hub, then quit and reopen it."
        case "noDB": return "Couldn't find Notification Center's database on this macOS."
        case "error": return "Couldn't read notifications (the format may have changed)."
        default: return "Checking…"
        }
    }
}
