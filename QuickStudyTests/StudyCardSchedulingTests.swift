//
//  StudyCardSchedulingTests.swift
//  QuickStudyTests
//

import Foundation
import Testing
@testable import QuickStudy

struct StudyCardSchedulingTests {
    private let calendar: Calendar
    private let today: Date

    init() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        self.calendar = calendar
        today = calendar.date(from: DateComponents(year: 2026, month: 6, day: 15, hour: 20))!
    }

    private func day(_ offset: Int) -> Date {
        calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: today))!
    }

    @Test func cramOnOneEveningPromotesOnlyOnce() {
        var card = StudyCard(question: "Q", answer: "A")
        for _ in 1...5 {
            card.recordAnswer(correct: true, on: today, calendar: calendar)
        }
        #expect(card.box == 1)
        #expect(card.dueDate == day(1))
        #expect(!card.isMastered)
    }

    @Test func earlyCorrectAnswerKeepsBoxAndDueDate() {
        var card = StudyCard(question: "Q", answer: "A", box: 3, dueDate: day(4))
        card.recordAnswer(correct: true, on: today, calendar: calendar)
        #expect(card.box == 3)
        #expect(card.dueDate == day(4))
        #expect(card.lastReviewedAt == today)
    }

    @Test(arguments: [(0, 0), (3, 1), (4, 2), (5, 3)], [0, 10])
    func everyMissComesBackTomorrow(boxes: (before: Int, after: Int), dueOffset: Int) {
        var card = StudyCard(question: "Q", answer: "A", box: boxes.before, dueDate: day(dueOffset))
        card.recordAnswer(correct: false, on: today, calendar: calendar)
        #expect(card.box == boxes.after)
        #expect(card.missCount == 1)
        #expect(card.dueDate == day(1))
    }

    @Test func correctAnswerAfterAMissKeepsTomorrow() {
        var card = StudyCard(question: "Q", answer: "A")
        card.recordAnswer(correct: false, on: today, calendar: calendar)
        card.recordAnswer(correct: true, on: today, calendar: calendar)
        #expect(card.box == ReviewSchedule.newBox)
        #expect(card.dueDate == day(1))
    }

    @Test(arguments: [0, -6])
    func dueAndOverdueCardsPromote(dueOffset: Int) {
        var card = StudyCard(question: "Q", answer: "A", box: 2, dueDate: day(dueOffset))
        card.recordAnswer(correct: true, on: today, calendar: calendar)
        #expect(card.box == 3)
        #expect(card.dueDate == day(7))
    }
}
