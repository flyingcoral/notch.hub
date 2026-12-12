//
//  HubKeyboard.swift
//  boringNotch
//
//  NotchHub: typing inside the notch. The notch panel is non-activating and only becomes key
//  when a text field is clicked (becomesKeyOnlyIfNeeded), so buttons never steal focus.
//  When a text field goes away (notch closes, tab changes), hand the keyboard back to the
//  app you were in.
//

import AppKit
import SwiftUI

enum HubKeyboard {
    @MainActor
    static func releaseFocus() {
        guard let window = NSApp.keyWindow, window is BoringNotchSkyLightWindow else { return }
        window.makeFirstResponder(nil)
        NSWorkspace.shared.frontmostApplication?.activate()
    }
}

extension View {
    /// Use on any notch view that holds a TextField.
    func hubReleasesKeyboardOnDisappear() -> some View {
        onDisappear { HubKeyboard.releaseFocus() }
    }

    /// Fades the trailing edge of a horizontal scroller so clipped chips read as scrollable.
    func hubTrailingFade(width: CGFloat = 24) -> some View {
        mask(
            HStack(spacing: 0) {
                Rectangle()
                LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: width)
            }
        )
    }
}
