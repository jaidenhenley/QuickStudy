//
//  ReleaseNotes.swift
//  QuickStudy
//

import UIKit

enum ReleaseNotes {
    static let current = ReleaseNote(
        release: 3,
        version: "2.1",
        headline: String(localized: "Get from your notes to your first quiz faster, and fix what you miss."),
        features: [
            .init(
                symbol: "checkmark.circle",
                title: String(localized: "Quiz yourself right away"),
                detail: String(localized: "Save a set, then tap Quiz Me Now while your notes are still fresh.")
            ),
            .init(
                symbol: "arrow.counterclockwise",
                title: String(localized: "Fix what you miss"),
                detail: String(localized: "Retry missed cards after a quiz, or drill them from Today or Stats.")
            ),
            .init(
                symbol: "calendar",
                title: String(localized: "A fairer schedule"),
                detail: String(localized: "Extra practice no longer pushes cards further away, and every card you miss comes back tomorrow.")
            ),
            .init(
                symbol: "keyboard",
                title: String(localized: "Type your own cards"),
                detail: String(localized: "Type Cards is now in New Set, and it's always free.")
            ),
            .init(
                symbol: "flame.fill",
                title: String(localized: "Smarter Streak Freezes"),
                detail: String(localized: "They're only used when they can save your streak.")
            )
        ],
        proFeature: .init(
            symbol: "sparkles",
            title: "QuickStudy Pro",
            // A plural string cannot also vary by device in the String Catalog, so iPad has its own key.
            detail: UIDevice.current.userInterfaceIdiom == .pad
                ? String(localized: "\(ProProduct.hostedMonthlyLimit) cloud generations a month on any iPad.")
                : String(localized: "\(ProProduct.hostedMonthlyLimit) cloud generations a month on any iPhone.")
        ),
        cloudNotice: String(localized: "Your next set can be drafted in the cloud, with your permission.")
    )
}
