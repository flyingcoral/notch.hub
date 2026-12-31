//
//  HubClaudeView.swift
//  boringNotch
//
//  NotchHub: the Claude tab. Short approvals are answered here (the full command is shown);
//  everything else is a two-line summary with Open. The bolt on a row lets that project
//  through during focus.
//

import SwiftUI

struct HubClaudeView: View {
    @ObservedObject var claude = HubClaude.shared
    @ObservedObject var timer = HubFocusTimer.shared
    @State private var expanded: Set<UUID> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(claude.items) { item in row(item) }
                    if claude.items.isEmpty { empty }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear { claude.markAllSeen() }
        .onChange(of: claude.items.count) { claude.markAllSeen() }
    }

    private var header: some View {
        HStack(spacing: 8) {
            HubPaneLabel(text: "Claude")
            Text(claude.inFocus
                 ? "Focus on: only projects with ⚡ come through"
                 : "Everything comes through")
                .font(.system(size: 10))
                .foregroundStyle(HubTheme.textTertiary)
            Spacer()
            if let problem = problemText {
                Text(problem)
                    .font(.system(size: 10))
                    .foregroundStyle(Color(hubHex: 0xFF9F0A))
                    .lineLimit(1)
            }
            if claude.items.contains(where: { !$0.needsAnswer }) {
                Button("Clear") { claude.clearFinished() }
                    .buttonStyle(.plain)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(HubTheme.textSecondary)
            }
        }
    }

    private var problemText: String? {
        if claude.serverError != nil { return "Local hooks offline (see Settings)" }
        switch claude.cloudStatus {
        case "noAccess": return "Cloud: give Notch Hub Full Disk Access"
        case "error": return "Cloud: couldn't read notifications"
        default: return nil
        }
    }

    private var empty: some View {
        Text("Nothing from Claude yet. Local Claude Code sessions need the hooks from Settings → Notch Hub → Claude.")
            .font(.system(size: 12))
            .foregroundStyle(HubTheme.textTertiary)
            .padding(.top, 8)
    }

    private func row(_ item: HubClaudeItem) -> some View {
        let isExpanded = expanded.contains(item.id)
        return HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon(item))
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(item.needsAnswer ? Color(hubHex: 0xFF9F0A) : HubTheme.textTertiary)
                .frame(width: 18)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(item.project)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(HubTheme.textPrimary)
                        .lineLimit(1)
                    Text(item.headline)
                        .font(.system(size: 11))
                        .foregroundStyle(HubTheme.textSecondary)
                        .lineLimit(1)
                    Text(item.date, style: .relative)
                        .font(.system(size: 10))
                        .foregroundStyle(HubTheme.textTertiary)
                        .lineLimit(1)
                }
                if !item.detail.isEmpty {
                    Text(item.detail)
                        .font(.system(size: 11, design: item.kind == .approval ? .monospaced : .default))
                        .foregroundStyle(item.kind == .approval ? HubTheme.textPrimary : HubTheme.textSecondary)
                        .lineLimit(isExpanded ? 12 : 2)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(item.kind == .approval ? 6 : 0)
                        .background {
                            if item.kind == .approval {
                                RoundedRectangle(cornerRadius: 6).fill(HubTheme.surface3)
                            }
                        }
                        .onTapGesture {
                            if isExpanded { expanded.remove(item.id) } else { expanded.insert(item.id) }
                        }
                }
            }

            Spacer(minLength: 4)
            actions(item)
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8).fill(HubTheme.surface2))
    }

    @ViewBuilder
    private func actions(_ item: HubClaudeItem) -> some View {
        HStack(spacing: 6) {
            switch item.state {
            case .open where item.needsAnswer:
                small("Deny", fill: HubTheme.surface3, text: HubTheme.textPrimary) { claude.deny(item) }
                small("Allow", fill: .white, text: .black) { claude.allow(item) }
            case .allowed:
                status("Allowed")
            case .denied:
                status("Denied")
            case .answeredInClaude:
                status("Asked in Claude")
                small("Open", fill: HubTheme.surface3, text: HubTheme.textPrimary) { claude.open(item) }
            default:
                small("Open", fill: HubTheme.surface3, text: HubTheme.textPrimary) { claude.open(item) }
            }
            let on = claude.allowed.contains(item.projectKey)
            Button { claude.setAllowed(item.projectKey, !on) } label: {
                Image(systemName: on ? "bolt.fill" : "bolt.slash")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(on ? Color(hubHex: 0xFF9F0A) : HubTheme.textTertiary)
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(on ? "\(item.project) comes through during focus. Click to hold it back."
                     : "Held back during focus. Click to let \(item.project) through.")
            if !item.needsAnswer {
                Button { claude.dismiss(item) } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(HubTheme.textTertiary)
                        .frame(width: 16, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Dismiss")
            }
        }
    }

    private func small(_ label: String, fill: Color, text: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 11, weight: .semibold))
                .padding(.horizontal, 10)
                .frame(height: 22)
                .foregroundStyle(text)
                .background(Capsule().fill(fill))
        }
        .buttonStyle(.plain)
    }

    private func status(_ label: String) -> some View {
        Text(label)
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(HubTheme.textTertiary)
            .fixedSize()
    }

    private func icon(_ item: HubClaudeItem) -> String {
        switch item.kind {
        case .approval: return "hand.raised.fill"
        case .question: return "questionmark.bubble.fill"
        case .finished: return "checkmark.circle.fill"
        case .cloud: return "cloud.fill"
        }
    }
}
