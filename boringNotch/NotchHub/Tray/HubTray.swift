//
//  HubTray.swift
//  boringNotch
//
//  NotchHub: Files tray sources (brief 6.7): recent Downloads (live) and a pinned
//  Google Drive folder (Drive for desktop puts Drive under ~/Library/CloudStorage).
//  The drop zone itself is upstream's Shelf.
//

import AppKit
import Foundation

struct HubTrayFile: Identifiable, Hashable {
    let url: URL
    let name: String
    let modified: Date
    let isDirectory: Bool

    var id: URL { url }
}

@MainActor
final class HubTray: ObservableObject {
    static let shared = HubTray()

    static let driveBookmarkKey = "hub.tray.driveBookmark"
    static let recentCount = 10

    @Published private(set) var downloads: [HubTrayFile] = []
    @Published private(set) var downloadsError: String?
    @Published private(set) var driveRoot: URL?
    @Published private(set) var drivePath: [URL] = []
    @Published private(set) var driveItems: [HubTrayFile] = []

    private var watcher: DispatchSourceFileSystemObject?
    private var watchedFD: Int32 = -1

    /// The real ~/Downloads (not the sandbox container's). Needs the downloads entitlement.
    static var downloadsURL: URL {
        if let home = getpwuid(getuid())?.pointee.pw_dir {
            return URL(fileURLWithPath: String(cString: home)).appendingPathComponent("Downloads", isDirectory: true)
        }
        return URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Downloads", isDirectory: true)
    }

    var driveFolder: URL? { drivePath.last ?? driveRoot }

    private init() {
        restoreDriveBookmark()
    }

    // MARK: Downloads

    func startWatchingDownloads() {
        reloadDownloads()
        guard watcher == nil else { return }
        let fd = Darwin.open(Self.downloadsURL.path, O_EVTONLY)
        guard fd >= 0 else { return }
        watchedFD = fd
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .delete], queue: .main)
        source.setEventHandler {
            Task { @MainActor in
                // Browsers rename .download/.crdownload when done; give them a beat.
                try? await Task.sleep(for: .milliseconds(400))
                HubTray.shared.reloadDownloads()
            }
        }
        source.setCancelHandler { Darwin.close(fd) }
        source.resume()
        watcher = source
    }

    func reloadDownloads() {
        do {
            downloads = Array(try Self.list(Self.downloadsURL)
                .filter { !Self.isPartial($0.name) }
                .sorted { $0.modified > $1.modified }
                .prefix(Self.recentCount))
            downloadsError = nil
        } catch {
            downloadsError = "Can't read Downloads."
        }
    }

    private static func isPartial(_ name: String) -> Bool {
        let lower = name.lowercased()
        return lower.hasSuffix(".download") || lower.hasSuffix(".crdownload") || lower.hasSuffix(".part")
    }

    // MARK: Drive folder

    func pickDriveFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Pin folder"
        panel.message = "Pick a Google Drive folder (usually under CloudStorage → GoogleDrive-…)"
        let cloud = URL(fileURLWithPath: String(cString: getpwuid(getuid())!.pointee.pw_dir))
            .appendingPathComponent("Library/CloudStorage", isDirectory: true)
        if FileManager.default.fileExists(atPath: cloud.path) { panel.directoryURL = cloud }
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if let data = try? url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil) {
            UserDefaults.standard.set(data, forKey: Self.driveBookmarkKey)
        }
        setDriveRoot(url)
    }

    func unpinDriveFolder() {
        driveRoot?.stopAccessingSecurityScopedResource()
        UserDefaults.standard.removeObject(forKey: Self.driveBookmarkKey)
        driveRoot = nil
        drivePath = []
        driveItems = []
    }

    private func restoreDriveBookmark() {
        guard let data = UserDefaults.standard.data(forKey: Self.driveBookmarkKey) else { return }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &stale) else { return }
        if stale, let fresh = try? url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil) {
            UserDefaults.standard.set(fresh, forKey: Self.driveBookmarkKey)
        }
        setDriveRoot(url)
    }

    private func setDriveRoot(_ url: URL) {
        driveRoot?.stopAccessingSecurityScopedResource()
        _ = url.startAccessingSecurityScopedResource()
        driveRoot = url
        drivePath = []
        reloadDrive()
    }

    func reloadDrive() {
        guard let folder = driveFolder else { driveItems = []; return }
        driveItems = ((try? Self.list(folder)) ?? []).sorted {
            if $0.isDirectory != $1.isDirectory { return $0.isDirectory }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    func openFolder(_ file: HubTrayFile) {
        guard file.isDirectory else { return }
        drivePath.append(file.url)
        reloadDrive()
    }

    func goUp() {
        guard !drivePath.isEmpty else { return }
        drivePath.removeLast()
        reloadDrive()
    }

    // MARK: File actions

    func open(_ file: HubTrayFile) {
        if file.isDirectory && driveFolder.map({ file.url.path.hasPrefix($0.path) }) == true {
            openFolder(file)
        } else {
            NSWorkspace.shared.open(file.url)
        }
    }

    func copy(_ file: HubTrayFile) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([file.url as NSURL])
    }

    func reveal(_ file: HubTrayFile) {
        NSWorkspace.shared.activateFileViewerSelecting([file.url])
    }

    func addToShelf(_ file: HubTrayFile) {
        if let provider = NSItemProvider(contentsOf: file.url) {
            ShelfStateViewModel.shared.load([provider])
        }
    }

    // MARK: Listing

    private static func list(_ folder: URL) throws -> [HubTrayFile] {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .isDirectoryKey, .isPackageKey]
        return try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])
            .map { url in
                let values = try? url.resourceValues(forKeys: Set(keys))
                let isDirectory = (values?.isDirectory ?? false) && !(values?.isPackage ?? false)
                return HubTrayFile(url: url, name: url.lastPathComponent, modified: values?.contentModificationDate ?? .distantPast, isDirectory: isDirectory)
            }
    }
}
