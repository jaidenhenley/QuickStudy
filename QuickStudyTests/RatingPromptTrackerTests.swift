//
//  RatingPromptTrackerTests.swift
//  QuickStudyTests
//

import Foundation
import Testing
@testable import QuickStudy

struct RatingPromptTrackerTests {
    private func makeDefaults() throws -> UserDefaults {
        let name = "RatingPromptTrackerTests.\(UUID().uuidString)"
        return try #require(UserDefaults(suiteName: name))
    }

    @Test func asksAfterThreeFinishedSessions() throws {
        let tracker = RatingPromptTracker(defaults: try makeDefaults(), version: "2.0")
        tracker.noteFinishedOwnSession()
        tracker.noteFinishedOwnSession()
        #expect(!tracker.shouldAsk(fixedEveryMiss: false))
        tracker.noteFinishedOwnSession()
        #expect(tracker.shouldAsk(fixedEveryMiss: false))
    }

    @Test func fixingEveryMissAsksFromTheSecondSession() throws {
        let tracker = RatingPromptTracker(defaults: try makeDefaults(), version: "2.0")
        tracker.noteFinishedOwnSession()
        #expect(!tracker.shouldAsk(fixedEveryMiss: true))
        tracker.noteFinishedOwnSession()
        #expect(tracker.shouldAsk(fixedEveryMiss: true))
    }

    @Test func asksOncePerVersion() throws {
        let defaults = try makeDefaults()
        let tracker = RatingPromptTracker(defaults: defaults, version: "2.0")
        (1...3).forEach { _ in tracker.noteFinishedOwnSession() }
        tracker.markAsked()
        #expect(!tracker.shouldAsk(fixedEveryMiss: true))
        #expect(RatingPromptTracker(defaults: defaults, version: "2.1").shouldAsk(fixedEveryMiss: false))
    }
}
