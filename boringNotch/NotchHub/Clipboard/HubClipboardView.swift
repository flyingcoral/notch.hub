//
//  HubClipboardView.swift
//  boringNotch
//
//  NotchHub: the Clipboard tab (brief 6.8). Search, type filter, pin, click or ↵ to copy back.
//  ⌥⌘V opens straight here with the search field focused; ↑/↓ move, ↵ copies.
//

import SwiftUI

struct HubClipboardView: View {
    @ObservedObject var clipboard = HubClipboard.shared
    @FocusState private var searchFocused: Bool
    @State private var selection: UUID?
    @State private var copiedID: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            list
        }
        .padding(.horizontal, 12)
        .padding(.top, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .hubReleasesKeyboardOnDisappear()
        .onAppear {
            selection = clipboard.visibleItems.first?.id
            if HubClipboardHotkey.consumeFocusRequest() {
                HubClipboardHotkey.makeNotchKey()
                searchFocused = true
            }
        }
        .onChange(of: clipboard.search) { selection = clipboard.visibleItems.first?.id }
        .onChange(of: clipboard.kindFilter) { selection = clipboard.visibleItems.first?.id }
    }

    private var header: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundStyle(HubTheme.textTertiary)
                TextField("Search clipboard", text: $clipboard.search)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .focused($searchFocused)
                    .onSubmit { useSelection() }
                    .onKeyPress(.downArrow) { move(1); return .handled }
                    .onKeyPress(.upArrow) { move(-1); return .handled }
                    .onKeyPress(.escape) { HubKeyboard.releaseFocus(); return .handled }
            }
            .padding(.horizontal, 8)
            .frame(width: 260, height: 26)
            .background(RoundedRectangle(cornerRadius: 8).fill(HubTheme.surface2))

            HubPill(label: "All", selected: clipboard.kindFilter == nil) { clipboard.kindFilter = nil }
            ForEach(HubClipKind.allCases, id: \.self) { kind in
                HubPill(label: kind.rawValue, selected: clipboard.kindFilter == kind) {
                    clipboard.kindFilter = clipboard.kindFilter == kind ? nil : kind
                }
            }
            Spacer()
            Text("\(clipboard.items.count) items · ⌥⌘V")
                .font(.system(size: 10))
                .foregroundStyle(HubTheme.textTertiary)
        }
    }

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(clipboard.visibleItems) { clip in
                        row(clip)
                            .id(clip.id)
                    }
                    if clipboard.visibleItems.isEmpty {
                        Text(clipboard.items.isEmpty ? "Copy something and it shows up here." : "No matches.")
                            .font(.system(size: 12))
                            .foregroundStyle(HubTheme.textTertiary)
                            .padding(.top, 8)
                    }
                }
            }
            .onChange(of: selection) {
                if let selection { proxy.scrollTo(selection) }
            }
        }
    }

    private func row(_ clip: HubClip) -> some View {
        let selected = clip.id == selection
        return HStack(spacing: 10) {
            if clip.kind == .image, let image = clipboard.image(for: clip) {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 30, height: 22)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
            } else {
                Image(systemName: clip.kind.symbol)
                    .font(.system(size: 11))
                    .foregroundStyle(HubTheme.textTertiary)
                    .frame(width: 30)
            }
            Text(clip.preview)
                .font(.system(size: 12, design: clip.kind == .text && clip.text.contains("{") ? .monospaced : .default))
                .foregroundStyle(clip.kind == .link ? HubTheme.meeting : HubTheme.textPrimary)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 8)
            if copiedID == clip.id {
                Text("Copied")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(HubTheme.music)
            }
            Text("\(clip.sourceApp) · \(clip.date.formatted(.relative(presentation: .numeric, unitsStyle: .narrow)))")
                .font(.system(size: 9))
                .foregroundStyle(HubTheme.textTertiary)
                .lineLimit(1)
            Button {
                clipboard.togglePin(clip)
            } label: {
                Image(systemName: clip.pinned ? "pin.fill" : "pin")
                    .font(.system(size: 10))
                    .foregroundStyle(clip.pinned ? HubTheme.pinned : HubTheme.textTertiary)
                    .frame(width: 20, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(clip.pinned ? "Unpin" : "Pin (kept forever)")
        }
        .padding(.horizontal, 8)
        .frame(height: 30)
        .background(RoundedRectangle(cornerRadius: 7).fill(selected ? HubTheme.surface3 : Color.clear))
        .contentShape(Rectangle())
        .onTapGesture { use(clip) }
        .onHover { if $0 { selection = clip.id } }
        .contextMenu {
            Button("Copy") { use(clip) }
            Button(clip.pinned ? "Unpin" : "Pin") { clipboard.togglePin(clip) }
            Divider()
            Button("Delete") { clipboard.delete(clip) }
        }
    }

    private func move(_ step: Int) {
        let visible = clipboard.visibleItems
        guard !visible.isEmpty else { return }
        let index = visible.firstIndex { $0.id == selection } ?? -1
        let next = min(max(index + step, 0), visible.count - 1)
        selection = visible[next].id
    }

    private func useSelection() {
        if let clip = clipboard.visibleItems.first(where: { $0.id == selection }) ?? clipboard.visibleItems.first {
            use(clip)
        }
    }

    private func use(_ clip: HubClip) {
        clipboard.use(clip)
        copiedID = clip.id
        selection = clip.id
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            if copiedID == clip.id { copiedID = nil }
        }
    }
}

/// ⌥⌘V plumbing: the app delegate opens the notch on the Clipboard tab and asks the
/// view to focus its search field.
@MainActor
enum HubClipboardHotkey {
    private static var focusRequested = false

    static func requestFocus() {
        focusRequested = true
        BoringViewCoordinator.shared.currentView = .clipboard
    }

    static func consumeFocusRequest() -> Bool {
        defer { focusRequested = false }
        return focusRequested
    }

    static func makeNotchKey() {
        NSApp.windows.first { $0 is BoringNotchSkyLightWindow && $0.isVisible }?.makeKey()
    }
}
