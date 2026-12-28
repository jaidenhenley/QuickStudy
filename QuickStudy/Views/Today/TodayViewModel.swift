//
//  TodayViewModel.swift
//  QuickStudy
//
//  Created by Jaiden Henley on 1/24/26.
//

import Foundation

@MainActor
@Observable
class TodayViewModel {
    struct WeakestCardInfo {
        let id: UUID
        let question: String
        let missCount: Int
        let setID: UUID
        /// How many cards the drill asks, this one included.
        let drillCount: Int
    }

    struct UpNextEntry: Identifiable {
        let id: UUID
        let title: String
        let dueDate: Date
        let cardCount: Int
        let dayLabel: String
    }

    struct SessionSetCount: Identifiable {
        let id: UUID
        let title: String
        let cardCount: Int
    }

    struct GenerationSuggestion {
        let setID: UUID
        let topic: String
        let sourceTitle: String
        let cardCount: Int
    }

    struct QuizRoute: Hashable {
        let id = UUID()
        let cards: [StudyCard]

        static func == (lhs: QuizRoute, rhs: QuizRoute) -> Bool { lhs.id == rhs.id }
        func hash(into hasher: inout Hasher) { hasher.combine(id) }
    }

    private static let daysAwayBeforeWelcome = 3

    var streakCount: Int = 0
    var showsStreakLink = false
    var todayCardCount: Int = 0
    /// Due cards left over once today's session is full.
    var moreDueCount: Int = 0
    var isReturning: Bool = false
    var estimatedMin: Int = 0
    var weakestCard: WeakestCardInfo? = nil
    var upNext: [UpNextEntry] = []
    var sessionBreakdown: [SessionSetCount] = []
    var suggestion: GenerationSuggestion? = nil
    var hasReviewableCards: Bool = false
    var hasAnySets: Bool = false
    var isManualOnly: Bool = false
    /// The monthly allowance only covers drafting on the device or on PCC, so an iPhone with
    /// neither has just the one free cloud set until it is used.
    var hasOnlyFreeCloudSet: Bool = false
    var generationsRemaining: Int = GenerationAllowance.remaining
    var canGenerate: Bool = !GenerationAllowance.isExhausted
    var showsGenerationsPill: Bool = GenerationAllowance.used > 0
    var generationsResetLabel: String = TodayViewModel.resetLabel()
    var isPro: Bool = false
    var hostedRemaining: Int? = nil
    let generationsLimit: Int = GenerationAllowance.monthlyLimit
    let hostedLimit: Int = ProProduct.hostedMonthlyLimit

    /// 0: none used, 1: 1-3, 2: 4-9, 3: the whole allowance.
    var generationsUsedBucket: Int {
        switch generationsLimit - generationsRemaining {
        case 0: return 0
        case 1...3: return 1
        case 4...9: return 2
        default: return 3
        }
    }

    /// The line under the card count: a welcome after a break, or what is left once a
    /// session is full.
    var sessionNote: String? {
        switch (isReturning, moreDueCount > 0) {
        case (true, true): String(localized: "Welcome back. Start with \(todayCardCount) cards, the rest can wait.")
        case (true, false): String(localized: "Welcome back. \(todayCardCount) cards are ready.")
        case (false, true): String(localized: "\(moreDueCount) more are ready when you want them")
        case (false, false): nil
        }
    }

    // MARK: - Routes

    func sessionRoute(study: StudyViewModel) -> QuizRoute {
        study.loadTodaySession()
        return QuizRoute(cards: study.flashcards)
    }

    func weakestRoute(study: StudyViewModel) -> QuizRoute? {
        guard let weakest = weakestCard else { return nil }
        return QuizRoute(cards: study.drillCards(startingWith: weakest.id))
    }

    // MARK: - Derived

    func updateFromStudy(
        _ studyViewModel: StudyViewModel,
        sessions: SessionStore,
        store: StoreController,
        now: Date = Date(),
        calendar: Calendar = .current
    ) {
        let sets = studyViewModel.savedSets
        hasAnySets = !sets.isEmpty
        hasReviewableCards = sets.contains { !$0.cards.isEmpty }
        isPro = store.isPro
        hostedRemaining = store.hostedRemaining
        let noOnDeviceModel = AICapability.state(for: studyViewModel.aiSettings) == .unsupportedDevice
        isManualOnly = noOnDeviceModel && !isPro && (store.freeHostedGenerationUsed || HostedConsent.decision == .declined)
        hasOnlyFreeCloudSet = noOnDeviceModel && !isPro && !isManualOnly
        generationsRemaining = GenerationAllowance.remaining(now: now)
        canGenerate = isPro || !GenerationAllowance.isExhausted
        showsGenerationsPill = isPro || hasReviewableCards || GenerationAllowance.used(now: now) > 0 || isManualOnly
        generationsResetLabel = Self.resetLabel(now: now, calendar: calendar)
        let studied = sessions.studiedDays(calendar: calendar)
        let frozen = StreakCalculator.applyingFreezes(
            studiedDays: studied,
            frozenDays: StreakStore.frozenDays,
            now: now,
            calendar: calendar
        )
        if frozen != StreakStore.frozenDays { StreakStore.setFrozenDays(frozen) }

        let streak = StreakCalculator.summary(
            studiedDays: studied,
            frozenDays: frozen,
            now: now,
            calendar: calendar
        )
        streakCount = streak.current
        showsStreakLink = streak.longest > 0
        isReturning = studied.max().map {
            let days = calendar.dateComponents([.day], from: $0, to: calendar.startOfDay(for: now)).day ?? 0
            return days >= Self.daysAwayBeforeWelcome
        } ?? false
        computeTodaySession(from: studyViewModel, now: now, calendar: calendar)
        computeWeakestCard(from: studyViewModel)
        computeUpNext(from: sets, now: now, calendar: calendar)
        computeSuggestion(from: sets)
    }

    private static func resetLabel(now: Date = Date(), calendar: Calendar = .current) -> String {
        GenerationAllowance.resetDate(now: now, calendar: calendar)
            .formatted(.dateTime.month(.wide).day())
    }

    private func computeSuggestion(from sets: [StudySet]) {
        guard let weakest = weakestCard,
              let set = sets.first(where: { $0.id == weakest.setID }) else {
            suggestion = nil
            return
        }
        suggestion = GenerationSuggestion(
            setID: set.id,
            topic: Self.topic(from: weakest.question),
            sourceTitle: set.title,
            cardCount: 3
        )
    }

    /// Weakest cards first, then soonest-due, capped to a normal session size.
    func practiceAnywayCards(from sets: [StudySet]) -> [StudyCard] {
        Array(
            sets.flatMap(\.cards)
                .sorted {
                    if $0.missCount != $1.missCount { return $0.missCount > $1.missCount }
                    return ($0.dueDate ?? .distantPast) < ($1.dueDate ?? .distantPast)
                }
                .prefix(StudyViewModel.sessionSize)
        )
    }

    /// Longest stems first, so "what is the X" does not match "what is" and leave "the X".
    /// Other languages keep their article ("la clorofila"), which reads naturally after the
    /// localized "cards on …" phrase.
    private static let questionStems = [
        "what is the", "what is a", "what is an", "what is",
        "what are the", "what are", "what does the", "what does", "what do",
        "when should you use", "when does", "when do",
        "how does the", "how does", "how do",
        "why does", "why do", "which", "define", "explain",
        "qué es", "qué son", "cuáles son", "cuál es",
        "qu’est-ce que", "qu'est-ce que", "quels sont", "quelles sont", "quel est", "quelle est", "que sont",
        "was ist", "was sind",
        "o que é", "o que são", "quais são", "qual é"
    ]

    /// Japanese and Korean put the question word last.
    private static let questionEndings = [
        "とは何ですか", "とは何か", "は何ですか", "は何か",
        "이란 무엇인가요", "란 무엇인가요", "은 무엇인가요", "는 무엇인가요",
        "이란 무엇인가", "란 무엇인가", "은 무엇인가", "는 무엇인가"
    ]

    static func topic(from question: String) -> String {
        let punctuation = CharacterSet(charactersIn: "?.¿？。").union(.whitespacesAndNewlines)
        var text = question.trimmingCharacters(in: punctuation)
        let lowered = text.lowercased()
        if let stem = questionStems.first(where: { lowered.hasPrefix($0 + " ") }) {
            text = String(text.dropFirst(stem.count)).trimmingCharacters(in: .whitespaces)
        } else if let ending = questionEndings.first(where: { text.hasSuffix($0) && text.count > $0.count }) {
            text = String(text.dropLast(ending.count))
        }
        return text
    }

    /// Half a minute a card.
    static func estimatedMinutes(forCards count: Int) -> Int {
        count == 0 ? 0 : max(1, count / 2)
    }

    private func computeTodaySession(from study: StudyViewModel, now: Date, calendar: Calendar) {
        let session = study.sessionCards(asOf: now, calendar: calendar)
        todayCardCount = session.count
        moreDueCount = study.dueCards(asOf: now, calendar: calendar).count - session.count
        estimatedMin = Self.estimatedMinutes(forCards: session.count)

        let sessionIDs = Set(session.map(\.id))
        sessionBreakdown = study.savedSets.compactMap { set in
            let count = set.cards.filter { sessionIDs.contains($0.id) }.count
            guard count > 0 else { return nil }
            return SessionSetCount(id: set.id, title: set.title, cardCount: count)
        }
        .sorted { $0.cardCount > $1.cardCount }
    }

    private func computeWeakestCard(from study: StudyViewModel) {
        let missed = study.savedSets.flatMap { set in
            set.cards
                .filter { $0.missCount > 0 }
                .map { (card: $0, setID: set.id) }
        }
        guard let worst = missed.max(by: { $0.card.missCount < $1.card.missCount }) else {
            weakestCard = nil
            return
        }
        weakestCard = WeakestCardInfo(
            id: worst.card.id,
            question: worst.card.question,
            missCount: worst.card.missCount,
            setID: worst.setID,
            drillCount: study.drillCards(startingWith: worst.card.id).count
        )
    }

    private func computeUpNext(from sets: [StudySet], now: Date, calendar: Calendar) {
        upNext = sets.compactMap { set in
            guard let next = set.nextDueDate(after: now, calendar: calendar) else { return nil }
            let count = set.cardsDue(on: next, calendar: calendar)
            guard count > 0 else { return nil }
            return UpNextEntry(
                id: set.id,
                title: set.title,
                dueDate: next,
                cardCount: count,
                dayLabel: Self.dayLabel(for: next, now: now, calendar: calendar)
            )
        }
        .sorted { $0.dueDate < $1.dueDate }
    }

    private static func dayLabel(for date: Date, now: Date, calendar: Calendar) -> String {
        if calendar.isDateInTomorrow(date) { return String(localized: "Tomorrow") }
        let days = calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: now),
            to: calendar.startOfDay(for: date)
        ).day ?? 0
        if days < 7 {
            return date.formatted(.dateTime.weekday(.wide))
        }
        return date.formatted(.dateTime.month(.abbreviated).day())
    }
}
