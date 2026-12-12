//
//  HubTrayView.swift
//  boringNotch
//
//  NotchHub: the Tray tab — upstream Shelf drop zone + Recent Downloads + pinned Drive folder.
//  Drag any row out into Slack / Mail / WhatsApp / a browser upload. Right-click for more.
//

import SwiftUI
import UniformTypeIdentifiers

struct HubTrayView: View {
    @ObservedObject var tray = HubTray.shared
    @StateObject private var quickLook = QuickLookService()

    var body: some View {
        HStack(alignment: .top, spacing: HubTheme.paneSpacing) {
            ShelfView()
                .frame(width: 400)
            HubPaneDivider()
            downloadsColumn
                .frame(maxWidth: .infinity, alignment: .topLeading)
            HubPaneDivider()
            driveColumn
                .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .padding(.horizontal, 6)
        .padding(.top, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .quickLookPresenter(using: quickLook)
        .onAppear {
            tray.startWatchingDownloads()
            tray.reloadDrive()
        }
    }

    private var downloadsColumn: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                HubPaneLabel(text: "Recent downloads")
                Spacer()
                Button {
                    tray.reloadDownloads()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(HubTheme.textTertiary)
                }
                .buttonStyle(.plain)
            }
            if let error = tray.downloadsError {
                Text(error)
                    .font(.system(size: 11))
                    .foregroundStyle(HubTheme.destructive)
            }
            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(tray.downloads) { file in
                        HubTrayRow(file: file, showsDate: true, quickLook: quickLook)
                    }
                }
            }
        }
    }

    private var driveColumn: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                if !tray.drivePath.isEmpty {
                    Button {
                        tray.goUp()
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(HubTheme.textSecondary)
                    }
                    .buttonStyle(.plain)
                }
                HubPaneLabel(text: tray.driveFolder?.lastPathComponent ?? "Google Drive")
                    .lineLimit(1)
                Spacer()
                if tray.driveRoot != nil {
                    Menu {
                        Button("Change folder…") { tray.pickDriveFolder() }
                        Button("Unpin") { tray.unpinDriveFolder() }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(HubTheme.textTertiary)
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                }
            }
            if tray.driveRoot == nil {
                Text("Pin a Google Drive folder to browse and share from here.")
                    .font(.system(size: 11))
                    .foregroundStyle(HubTheme.textTertiary)
                Button("Pick folder…") { tray.pickDriveFolder() }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(HubTheme.meeting)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(tray.driveItems) { file in
                            HubTrayRow(file: file, showsDate: false, quickLook: quickLook)
                        }
                    }
                }
            }
        }
    }
}

struct HubTrayRow: View {
    let file: HubTrayFile
    let showsDate: Bool
    @ObservedObject var quickLook: QuickLookService
    @ObservedObject var tray = HubTray.shared

    var body: some View {
        HStack(spacing: 8) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: file.url.path))
                .resizable()
                .frame(width: 18, height: 18)
            Text(file.name)
                .font(.system(size: 12))
                .foregroundStyle(HubTheme.textPrimary)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 4)
            if showsDate {
                Text(file.modified.formatted(.relative(presentation: .numeric, unitsStyle: .narrow)))
                    .font(.system(size: 9))
                    .foregroundStyle(HubTheme.textTertiary)
                    .lineLimit(1)
            } else if file.isDirectory {
                Image(systemName: "chevron.right")
                    .font(.system(size: 9))
                    .foregroundStyle(HubTheme.textTertiary)
            }
        }
        .frame(height: HubTheme.rowHeight)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { tray.open(file) }
        .onTapGesture { if file.isDirectory { tray.open(file) } }
        .onDrag { NSItemProvider(contentsOf: file.url) ?? NSItemProvider() }
        .contextMenu {
            Button("Open") { tray.open(file) }
            if !file.isDirectory {
                Button("Quick Look") { quickLook.show(urls: [file.url]) }
            }
            Button("Copy") { tray.copy(file) }
            Button("Reveal in Finder") { tray.reveal(file) }
            ShareLink("Share…", item: file.url)
            Divider()
            Button("Park on Shelf") { tray.addToShelf(file) }
        }
    }
}
