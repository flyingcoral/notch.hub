//
//  HubClaudeView.swift
//  boringNotch
//
//  NotchHub: the Claude tab. Answer from here: Allow/Deny a permission (the exact command is shown),
//  pick an answer to Claude's question, approve a plan or tell Claude what to change.
//  Everything else is a short plain-words summary with Open, which jumps to the session.
//

import SwiftUI

struct HubClaudeView: View {
    @EnvironmentObject var vm: BoringViewModel
    @ObservedObject var claude = HubClaude.shared
    @ObservedObject var timer = HubFocusTimer.shared
    @State private var expanded: Set<UUID> = []
    /// Question picks per item: question text → chosen labels.
    @State private var picks: [UUID: [String: [String]]] = [:]
    @State private var feedback: [UUID: String] = [:]

    private let orange = Color(hubHex: 0xFF9F0A)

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
        .hubReleasesKeyboardOnDisappear()
        .onAppear { claude.markAllSeen() }
        .onChange(of: claude.items.count) { claude.markAllSeen() }
    }

    private var header: some View {
        HStack(spacing: 8) {
            HubPaneLabel(text: "Claude")
            Text(claude.inFocus ? "Focus on: only projects set to show come through" : "Claude Code on this Mac")
                .font(.system(size: 10))
                .foregroundStyle(HubTheme.textTertiary)
            Spacer()
            if let problem = problemText {
                Text(problem)
                    .font(.system(size: 10))
                    .foregroundStyle(orange)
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
        if claude.serverError != nil { return "Hooks offline (see Settings)" }
        switch claude.cloudStatus {
        case "noAccess": return "Cloud: needs Full Disk Access"
        case "error": return "Cloud: couldn't read notifications"
        default: return nil
        }
    }

    private var empty: some View {
        Text("Nothing waiting. Claude Code sessions on this Mac show here: approvals, questions, plans and finished turns.")
            .font(.system(size: 12))
            .foregroundStyle(HubTheme.textTertiary)
            .padding(.top, 8)
    }

    // MARK: Row

    private func row(_ item: HubClaudeItem) -> some View {
        let live = claude.canAnswer(item)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: icon(item))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(live ? orange : HubTheme.textTertiary)
                    .frame(width: 16)
                Text(item.headline)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(HubTheme.textPrimary)
                    .lineLimit(1)
                Text("\(item.project) · \(item.source == .cloud ? "cloud" : item.origin.appName)")
                    .font(.system(size: 10))
                    .foregroundStyle(HubTheme.textTertiary)
                    .lineLimit(1)
                Text(item.date, style: .relative)
                    .font(.system(size: 10))
                    .foregroundStyle(HubTheme.textTertiary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                focusToggle(item)
                if !item.needsAnswer || !live {
                    iconButton("xmark", help: "Dismiss") { claude.dismiss(item) }
                }
            }

            Group {
                switch item.kind {
                case .question where live: questionBody(item)
                case .plan where live: planBody(item)
                default: detailText(item)
                }
            }
            .padding(.leading, 24)

            HStack(spacing: 6) {
                Spacer()
                actions(item, live: live)
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8).fill(HubTheme.surface2))
    }

    @ViewBuilder
    private func detailText(_ item: HubClaudeItem) -> some View {
        if !item.detail.isEmpty {
            let isExpanded = expanded.contains(item.id)
            let mono = item.kind == .approval
            Text(item.detail)
                .font(.system(size: 11, design: mono ? .monospaced : .default))
                .foregroundStyle(mono ? HubTheme.textPrimary : HubTheme.textSecondary)
                .lineLimit(isExpanded ? 14 : 3)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(mono ? 6 : 0)
                .background { if mono { RoundedRectangle(cornerRadius: 6).fill(HubTheme.surface3) } }
                .onTapGesture { toggleExpanded(item.id) }
                .help(isExpanded ? "Click to collapse" : "Click to read all")
        }
    }

    private func questionBody(_ item: HubClaudeItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(item.questions, id: \.question) { q in
                VStack(alignment: .leading, spacing: 4) {
                    Text(q.question)
                        .font(.system(size: 12))
                        .foregroundStyle(HubTheme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 6) {
                        ForEach(q.options, id: \.self) { option in
                            let chosen = picks[item.id]?[q.question]?.contains(option.label) == true
                            Button { pick(item, q, option.label) } label: {
                                Text(option.label)
                                    .font(.system(size: 11, weight: .semibold))
                                    .lineLimit(1)
                                    .padding(.horizontal, 10)
                                    .frame(height: 24)
                                    .foregroundStyle(chosen ? Color.black : HubTheme.textPrimary)
                                    .background(Capsule().fill(chosen ? Color.white : HubTheme.surface3))
                            }
                            .buttonStyle(.plain)
                            .help(option.detail)
                        }
                    }
                }
            }
        }
    }

    private func planBody(_ item: HubClaudeItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ScrollView(.vertical) {
                Text(markdown(item.detail))
                    .font(.system(size: 11))
                    .foregroundStyle(HubTheme.textSecondary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 150)
            .padding(6)
            .background(RoundedRectangle(cornerRadius: 6).fill(HubTheme.surface3))
            TextField("Or tell Claude what to change…", text: Binding(
                get: { feedback[item.id] ?? "" },
                set: { feedback[item.id] = $0 }
            ))
            .textFieldStyle(.plain)
            .font(.system(size: 12))
            .padding(.horizontal, 8)
            .frame(height: 26)
            .background(RoundedRectangle(cornerRadius: 6).fill(HubTheme.surface3))
            .onSubmit { claude.sendPlanFeedback(item, feedback[item.id] ?? "") }
        }
    }

    @ViewBuilder
    private func actions(_ item: HubClaudeItem, live: Bool) -> some View {
        if live {
            switch item.kind {
            case .approval:
                small("Deny", primary: false) { claude.deny(item) }
                small("Allow", primary: true) { claude.allow(item) }
            case .question:
                small("Answer in Claude", primary: false) { claude.answerInClaude(item); vm.close() }
                if needsSend(item) {
                    small("Send", primary: true) { claude.answer(item, picks: picks[item.id] ?? [:]) }
                        .disabled(!allAnswered(item))
                }
            case .plan:
                small("Open in Claude", primary: false) { claude.answerInClaude(item); vm.close() }
                if !(feedback[item.id] ?? "").trimmingCharacters(in: .whitespaces).isEmpty {
                    small("Send feedback", primary: false) { claude.sendPlanFeedback(item, feedback[item.id] ?? "") }
                }
                small("Approve plan", primary: true) { claude.approvePlan(item) }
            default:
                EmptyView()
            }
        } else {
            if let status = statusText(item) {
                Text(status)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(HubTheme.textTertiary)
                    .lineLimit(1)
            }
            small("Open", primary: false) { claude.open(item); vm.close() }
                .help("Go to this session in \(item.source == .cloud ? "the Claude app" : item.origin.appName)")
        }
    }

    // MARK: Helpers

    private func focusToggle(_ item: HubClaudeItem) -> some View {
        let on = claude.allowed.contains(item.projectKey)
        return Button { claude.setAllowed(item.projectKey, !on) } label: {
            HStack(spacing: 3) {
                Image(systemName: on ? "bolt.fill" : "moon.fill")
                    .font(.system(size: 9, weight: .semibold))
                Text(on ? "Shows in focus" : "Hidden in focus")
                    .font(.system(size: 10, weight: .medium))
            }
            .foregroundStyle(on ? orange : HubTheme.textTertiary)
            .padding(.horizontal, 7)
            .frame(height: 20)
            .background(Capsule().strokeBorder(on ? orange.opacity(0.6) : HubTheme.divider, lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help("During a focus block: \(on ? "this project still comes through" : "this project only adds to the quiet count"). Click to change.")
    }

    private func statusText(_ item: HubClaudeItem) -> String? {
        switch item.state {
        case .allowed: return "Allowed"
        case .denied: return "Denied"
        case .answered: return item.answerNote ?? "Answered"
        case .answeredInClaude: return "Asked in \(item.origin.appName)"
        case .open: return item.needsAnswer ? "Asked in \(item.origin.appName)" : nil
        }
    }

    private func needsSend(_ item: HubClaudeItem) -> Bool {
        item.questions.count > 1 || item.questions.contains { $0.multiSelect }
    }

    private func allAnswered(_ item: HubClaudeItem) -> Bool {
        item.questions.allSatisfy { !(picks[item.id]?[$0.question] ?? []).isEmpty }
    }

    private func pick(_ item: HubClaudeItem, _ q: HubClaudeQuestion, _ label: String) {
        var chosen = picks[item.id]?[q.question] ?? []
        if q.multiSelect {
            if let i = chosen.firstIndex(of: label) { chosen.remove(at: i) } else { chosen.append(label) }
        } else {
            chosen = [label]
        }
        picks[item.id, default: [:]][q.question] = chosen
        // One single-choice question: a tap is the answer.
        if !needsSend(item) { claude.answer(item, picks: picks[item.id] ?? [:]) }
    }

    private func toggleExpanded(_ id: UUID) {
        if expanded.contains(id) { expanded.remove(id) } else { expanded.insert(id) }
    }

    private func markdown(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(text)
    }

    private func small(_ label: String, primary: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 11, weight: .semibold))
                .padding(.horizontal, 10)
                .frame(height: 22)
                .foregroundStyle(primary ? Color.black : HubTheme.textPrimary)
                .background(Capsule().fill(primary ? Color.white : HubTheme.surface3))
        }
        .buttonStyle(.plain)
    }

    private func iconButton(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(HubTheme.textTertiary)
                .frame(width: 16, height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private func icon(_ item: HubClaudeItem) -> String {
        switch item.kind {
        case .approval: return "hand.raised.fill"
        case .question: return "questionmark.bubble.fill"
        case .plan: return "list.bullet.clipboard.fill"
        case .needsYou: return "bell.fill"
        case .finished: return "checkmark.circle.fill"
        case .cloud: return "cloud.fill"
        }
    }
}
