//
//  AppState.swift
//  QuickStudy
//
//  Created by Jaiden Henley on 1/24/26.
//

import Foundation
import SwiftUI
import Combine

// MARK: - App-wide navigation and coordination state

/// Central observable state that coordinates navigation, tutorial flow,
/// and cross-view communication throughout the app.
@Observable
class AppState {

    // MARK: - Tab Navigation
    enum Tab: Hashable {
        case today
        case library
        case stats
    }

    var selectedTab: Tab = .today

    /// Handed from onboarding to Library, which owns the import coordinator.
    var pendingImportSource: ImportCoordinator.ImportSource? = nil

    /// Set by Today's empty state; Library opens New Set as it appears.
    var opensNewSet = false

    /// Bumped when the user leaves the results of a quiz on their own cards, which is when
    /// the first paywall is allowed to appear.
    private(set) var ownQuizzesFinished = 0

    func noteOwnQuizFinished() {
        ownQuizzesFinished += 1
    }

    /// True while the first paywall is still to come, or has shown since the app was last
    /// opened. A rating request never shares a visit with it.
    var holdsRatingPrompt = false

}
