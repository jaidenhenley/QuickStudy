//
//  QuizSessionViewModel.swift
//  QuickStudy
//
//  Created by Jaiden Henley on 9/10/26.
//

import Foundation

@MainActor
@Observable
final class QuizSessionViewModel {
    enum Phase: Equatable {
        case answering
        case revealed(correct: Bool)
        case finished
    }

    enum QuestionState: Equatable {
        case correct
        case wrong
        case current
        case upcoming
    }

    struct Reinforcement: Identifiable {
        let id: UUID
        let question: String
        let setTitle: String
        let missed: Int
    }

    struct Summary {
        let cardCount: Int
        let correctCount: Int
        let accuracy: Double
        let elapsedLabel: String
        let elapsedSpoken: String
        let streak: Int
        let cardsVsYesterday: Int?
        /// Cards still missed; a retry removes the ones it fixed.
        var reinforcement: [Reinforcement]
        let headline: String
        let subtitle: String
        let subtitleSpoken: String
        let hasMoreDue: Bool
        /// How many misses the last retry fixed, set only once none are left.
        var fixedCount: Int? = nil
    }

    private(set) var questions: [QuizQuestion] = []
    private(set) var index = 0
    private(set) var session = StudySession()
    private(set) var phase: Phase = .answering
    private(set) var summary: Summary?
    private(set) var isRetrying = false
    /// True once a full session on the user's own cards is done, sample sets excluded.
    private(set) var finishedOwnSession = false
    /// Kept apart from `session`: a retry is practice, so it never reaches the schedule,
    /// the history or the first score.
    private var retryResults: [StudySession.Result] = []
    private var roundStartedAt = Date()
    @ObservationIgnored private var firstMissCount = 0
    @ObservationIgnored private var answeredCardSnapshot: StudyCard?

    var selectedChoice: Int?
    var showsHint = false

    var current: QuizQuestion? {
        questions.indices.contains(index) ? questions[index] : nil
    }

    /// The source quotes the answer, so it stays hidden until the question is submitted.
    var isWhyAvailable: Bool {
        if case .revealed = phase { return true }
        return false
    }

    var isLastQuestion: Bool { index + 1 == questions.count }

    var positionLabel: String {
        isRetrying
            ? String(localized: "Retry · \(index + 1) of \(questions.count)")
            : String(localized: "Session · \(index + 1) of \(questions.count)")
    }

    var positionAccessibilityLabel: String {
        isRetrying
            ? String(localized: "Retry, question \(index + 1) of \(questions.count)")
            : String(localized: "Session, question \(index + 1) of \(questions.count)")
    }

    func elapsedLabel(now: Date = Date()) -> String {
        let total = Int(now.timeIntervalSince(roundStartedAt))
        return Duration.seconds(total).formatted(.time(pattern: .minuteSecond(padMinuteToLength: 1)))
    }

    var states: [QuestionState] {
        let results = isRetrying ? retryResults : session.results
        return questions.indices.map { position in
            if let result = results.first(where: { $0.cardID == questions[position].cardID }) {
                return result.correct ? .correct : .wrong
            }
            return position == index ? .current : .upcoming
        }
    }

    func start(with questions: [QuizQuestion]) {
        self.questions = questions
        index = 0
        session = StudySession()
        roundStartedAt = session.startedAt
        isRetrying = false
        retryResults = []
        summary = nil
        phase = questions.isEmpty ? .finished : .answering
        answeredCardSnapshot = nil
        reset()
    }

    func startNextSession(study: StudyViewModel) {
        start(with: study.sessionQuestions(for: study.sessionCards()))
    }

    func startRetry(study: StudyViewModel) {
        guard let summary, !summary.reinforcement.isEmpty else { return }
        if !isRetrying { firstMissCount = summary.reinforcement.count }
        questions = study.sessionQuestions(for: summary.reinforcement.compactMap { study.card(for: $0.id) })
        index = 0
        retryResults = []
        roundStartedAt = Date()
        answeredCardSnapshot = nil
        isRetrying = true
        reset()
        phase = .answering
    }

    func submit(study: StudyViewModel) {
        guard let question = current, let selected = selectedChoice else { return }
        let correct = selected == question.correctIndex

        guard !isRetrying else {
            retryResults.append(result(for: question, correct: correct, boxAfter: question.boxBefore))
            phase = .revealed(correct: correct)
            return
        }

        answeredCardSnapshot = study.card(for: question.cardID)
        study.recordAnswer(for: question.cardID, correct: correct)
        session.results.append(
            result(
                for: question,
                correct: correct,
                boxAfter: study.box(for: question.cardID) ?? question.boxBefore
            )
        )
        phase = .revealed(correct: correct)
    }

    private func result(for question: QuizQuestion, correct: Bool, boxAfter: Int) -> StudySession.Result {
        StudySession.Result(
            cardID: question.cardID,
            setID: question.setID,
            correct: correct,
            answeredAt: Date(),
            mode: .multipleChoice,
            boxBefore: question.boxBefore,
            boxAfter: boxAfter
        )
    }

    func advance(study: StudyViewModel, sessions: SessionStore) {
        answeredCardSnapshot = nil
        if index + 1 < questions.count {
            index += 1
            reset()
            phase = .answering
        } else if isRetrying {
            finishRetry()
        } else {
            session.endedAt = Date()
            sessions.record(session)
            study.flushPendingChanges()
            finishedOwnSession = session.results.contains { study.isUserSet($0.setID) }
            summary = makeSummary(study: study, sessions: sessions)
            phase = .finished
        }
    }

    private func finishRetry() {
        let stillMissed = Set(retryResults.filter { !$0.correct }.map(\.cardID))
        summary?.reinforcement.removeAll { !stillMissed.contains($0.id) }
        summary?.fixedCount = stillMissed.isEmpty ? firstMissCount : nil
        phase = .finished
    }

    /// Leaving mid-session still counts the questions the user actually answered.
    func recordPartialSessionIfNeeded(study: StudyViewModel, sessions: SessionStore) {
        guard session.endedAt == nil, !session.results.isEmpty else { return }
        session.endedAt = Date()
        sessions.record(session)
        study.flushPendingChanges()
    }

    /// A misread question shouldn't cost the user their scheduling progress.
    func undo(study: StudyViewModel) {
        if isRetrying {
            guard let question = current else { return }
            retryResults.removeAll { $0.cardID == question.cardID }
            reset()
            phase = .answering
            return
        }
        guard let question = current,
              let snapshot = answeredCardSnapshot, snapshot.id == question.cardID,
              let position = session.results.lastIndex(where: { $0.cardID == question.cardID }) else { return }
        session.results.remove(at: position)
        study.restoreScheduling(from: snapshot)
        answeredCardSnapshot = nil
        reset()
        phase = .answering
    }

    private func makeSummary(study: StudyViewModel, sessions: SessionStore, calendar: Calendar = .current) -> Summary {
        let streak = StreakCalculator.summary(
            studiedDays: sessions.studiedDays(calendar: calendar),
            frozenDays: StreakStore.frozenDays
        ).current

        let yesterday = calendar.date(byAdding: .day, value: -1, to: Date())
        let yesterdayCards = yesterday.map { sessions.cardsStudied(on: $0, calendar: calendar) } ?? 0

        let missCounts = session.results
            .filter { !$0.correct }
            .reduce(into: [UUID: Int]()) { $0[$1.cardID, default: 0] += 1 }

        let reinforcement = questions
            .compactMap { question -> Reinforcement? in
                guard let missed = missCounts[question.cardID] else { return nil }
                return Reinforcement(
                    id: question.cardID,
                    question: question.prompt,
                    setTitle: question.setTitle,
                    missed: missed
                )
            }
            .sorted { $0.missed > $1.missed }

        let elapsedSpoken = Duration.seconds(Int(session.elapsed))
            .formatted(.units(allowed: [.minutes, .seconds], width: .wide))
        let isStrong = session.accuracy >= 0.5

        // Below 50% the headline already says "Session complete", so the subtitle drops it.
        return Summary(
            cardCount: session.cardCount,
            correctCount: session.correctCount,
            accuracy: session.accuracy,
            elapsedLabel: session.elapsedLabel,
            elapsedSpoken: elapsedSpoken,
            streak: streak,
            cardsVsYesterday: yesterdayCards > 0 ? session.cardCount - yesterdayCards : nil,
            reinforcement: reinforcement,
            headline: isStrong ? String(localized: "Nicely done") : String(localized: "Session complete"),
            subtitle: isStrong ? String(localized: "Session complete · \(session.elapsedLabel)") : session.elapsedLabel,
            subtitleSpoken: isStrong ? String(localized: "Session complete, \(elapsedSpoken)") : elapsedSpoken,
            hasMoreDue: !study.dueCards(calendar: calendar).isEmpty
        )
    }

    private func reset() {
        selectedChoice = nil
        showsHint = false
    }
}
