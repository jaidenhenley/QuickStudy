//
//  OnboardingViewModel.swift
//  QuickStudy
//

import Foundation

@MainActor
@Observable
final class OnboardingViewModel {
    enum Page: Hashable {
        case welcome, firstSource
    }

    enum Choice: Equatable {
        case demo
        case source(ImportCoordinator.ImportSource)
    }

    private static let completedKey = "qs_hasCompletedOnboarding"
    private static let paywallPendingKey = "qs_onboardingPaywallPending"

    static var hasCompleted: Bool { UserDefaults.standard.bool(forKey: completedKey) }

    static func markCompleted() {
        UserDefaults.standard.set(true, forKey: completedKey)
    }

    /// Set when onboarding ends and cleared once the paywall shows after the first quiz on
    /// the user's own cards. Persisted so killing the app between the two doesn't lose the moment.
    static var isPaywallPending: Bool { UserDefaults.standard.bool(forKey: paywallPendingKey) }

    static func setPaywallPending(_ pending: Bool) {
        UserDefaults.standard.set(pending, forKey: paywallPendingKey)
    }

    let pages: [Page] = [.welcome, .firstSource]
    var current: Page = .welcome
    private(set) var choice: Choice?

    var currentIndex: Int { pages.firstIndex(of: current) ?? 0 }
    var canGoBack: Bool { currentIndex > 0 }

    func advance() {
        guard let index = pages.firstIndex(of: current), index + 1 < pages.count else { return }
        current = pages[index + 1]
    }

    func goBack() {
        guard canGoBack else { return }
        current = pages[currentIndex - 1]
    }

    func choose(_ choice: Choice) {
        self.choice = choice
        Self.markCompleted()
    }
}
