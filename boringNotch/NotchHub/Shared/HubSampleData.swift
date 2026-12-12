//
//  HubSampleData.swift
//  boringNotch
//
//  NotchHub: placeholder data for M1. Each milestone replaces one block with real data:
//  meeting -> M5 (Calendar). Playlists went live in M2, tasks in M3.
//

import Foundation

struct HubSampleMeeting {
    let title: String
    let timeRange: String
    let detail: String
    let minutesAway: Int
}

enum HubSampleData {
    static let meeting = HubSampleMeeting(
        title: "Weekly product sync",
        timeRange: "10:30 – 11:00",
        detail: "Google Meet · 6 people",
        minutesAway: 12
    )
}
