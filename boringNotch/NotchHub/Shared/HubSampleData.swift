//
//  HubSampleData.swift
//  boringNotch
//
//  NotchHub: placeholder data for M1. Each milestone replaces one block with real data:
//  tasks -> M3 (Things 3), meeting -> M5 (Calendar), playlists -> M2 (Spotify).
//

import Foundation

struct HubSampleTask: Identifiable, Hashable {
    let id: Int
    let title: String
    let tag: String
}

struct HubSampleMeeting {
    let title: String
    let timeRange: String
    let detail: String
    let minutesAway: Int
}

enum HubSampleData {
    static let tasks: [HubSampleTask] = [
        HubSampleTask(id: 1, title: "Draft Q1 board memo", tag: "Deep"),
        HubSampleTask(id: 2, title: "Review lending risk dashboard", tag: "Work"),
        HubSampleTask(id: 3, title: "Reply to partner term sheet", tag: "Work"),
        HubSampleTask(id: 4, title: "Book physio", tag: "Personal"),
        HubSampleTask(id: 5, title: "Plan weekend trip", tag: "Personal"),
    ]

    static let taskTags = ["All", "Work", "Deep", "Personal"]

    static let meeting = HubSampleMeeting(
        title: "Weekly product sync",
        timeRange: "10:30 – 11:00",
        detail: "Google Meet · 6 people",
        minutesAway: 12
    )

    static let pinnedPlaylists = ["Focus Flow", "Late Night", "Road"]
}
