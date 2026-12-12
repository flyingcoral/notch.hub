//
//  HubQuiet.swift
//  boringNotch
//
//  NotchHub: Quiet 1h (brief 6.6). Filled in by M6.
//

import Foundation

@MainActor
final class HubQuiet: ObservableObject {
    static let shared = HubQuiet()

    @Published private(set) var isActive = false

    func toggle() {}
}
