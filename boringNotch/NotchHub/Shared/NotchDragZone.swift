//
//  NotchDragZone.swift
//  Notch Hub
//
//  The screen area where dragging a file opens the Shelf. Upstream used the
//  full open-notch size (960 x 280 in our build), which caught drags aimed at
//  other apps' top-of-window targets (e.g. Things' sidebar). We use the
//  physical notch (or menu-bar strip on non-notch screens) plus a small margin.
//

import AppKit

enum NotchDragZone {
    /// Extra room around the notch so the cursor doesn't need pixel precision.
    static let horizontalMargin: CGFloat = 24
    static let verticalMargin: CGFloat = 8

    static func region(for screen: NSScreen) -> CGRect {
        let frame = screen.frame

        var width: CGFloat = 185
        if let left = screen.auxiliaryTopLeftArea?.width,
           let right = screen.auxiliaryTopRightArea?.width {
            width = frame.width - left - right
        }

        var height = screen.safeAreaInsets.top
        if height <= 0 {
            height = frame.maxY - screen.visibleFrame.maxY // menu bar height
        }
        if height <= 0 { height = 32 }

        let w = width + horizontalMargin * 2
        let h = height + verticalMargin
        return CGRect(x: frame.midX - w / 2, y: frame.maxY - h, width: w, height: h)
    }

    /// Pasteboard types that mean "a file is being dragged": file URLs and file
    /// promises (Mail attachments, Photos, etc.). Text, links and app items
    /// such as Things to-dos don't count, so they never open the Shelf.
    static var fileTypes: [NSPasteboard.PasteboardType] {
        var types: [NSPasteboard.PasteboardType] = [.fileURL]
        types += NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) }
        return types
    }
}
