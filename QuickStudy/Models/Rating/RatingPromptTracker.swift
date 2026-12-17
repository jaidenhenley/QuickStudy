//
//  RatingPromptTracker.swift
//  QuickStudy
//

import Foundation

/// Decides when Session Complete may ask StoreKit for a rating. The choice rests on how much
/// someone has studied, never on how they scored or feel: App Review Guideline 3 counts
/// filtered feedback as manipulation.
struct RatingPromptTracker {
    private static let finishedKey = "qs_ownSessionsFinished"
    private static let askedVersionKey = "qs_ratingAskedVersion"
    private static let sessionsBeforeAsking = 3
    private static let sessionsBeforeAskingAfterRetry = 2

    private let defaults: UserDefaults
    private let version: String

    init(
        defaults: UserDefaults = .standard,
        version: String = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
    ) {
        self.defaults = defaults
        self.version = version
    }

    func noteFinishedOwnSession() {
        defaults.set(defaults.integer(forKey: Self.finishedKey) + 1, forKey: Self.finishedKey)
    }

    func shouldAsk(fixedEveryMiss: Bool) -> Bool {
        guard defaults.string(forKey: Self.askedVersionKey) != version else { return false }
        let finished = defaults.integer(forKey: Self.finishedKey)
        return finished >= (fixedEveryMiss ? Self.sessionsBeforeAskingAfterRetry : Self.sessionsBeforeAsking)
    }

    func markAsked() {
        defaults.set(version, forKey: Self.askedVersionKey)
    }
}
