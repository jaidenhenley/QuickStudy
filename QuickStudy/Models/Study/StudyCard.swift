//
//  StudyCard.swift
//  QuickStudy
//
//  Created by Jaiden Henley on 1/19/26.
//

import Foundation

struct StudyCard: Identifiable, Codable, Equatable {
    let id: UUID
    var question: String
    var answer: String
    var missCount: Int
    var box: Int
    var dueDate: Date?
    var lastReviewedAt: Date?
    var source: CardSource?
    var explanation: String?
    var distractors: [String]

    init(
        id: UUID = UUID(),
        question: String,
        answer: String,
        missCount: Int = 0,
        box: Int = ReviewSchedule.newBox,
        dueDate: Date? = nil,
        lastReviewedAt: Date? = nil,
        source: CardSource? = nil,
        explanation: String? = nil,
        distractors: [String] = []
    ) {
        self.id = id
        self.question = question
        self.answer = answer
        self.missCount = missCount
        self.box = box
        self.dueDate = dueDate
        self.lastReviewedAt = lastReviewedAt
        self.source = source
        self.explanation = explanation
        self.distractors = distractors
    }

    var isMastered: Bool {
        box >= ReviewSchedule.masteredBox
    }

    var progress: Double {
        ReviewSchedule.progress(forBox: box)
    }

    /// A nil `dueDate` means the card has never been scheduled, so it is due now.
    func isDue(asOf date: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard let dueDate else { return true }
        return calendar.startOfDay(for: dueDate) <= calendar.startOfDay(for: date)
    }

    mutating func recordAnswer(
        correct: Bool,
        on date: Date = Date(),
        calendar: Calendar = .current
    ) {
        let wasDue = isDue(asOf: date, calendar: calendar)
        lastReviewedAt = date

        guard correct else {
            missCount += 1
            box = ReviewSchedule.demote(box)
            // The quiz promises "tomorrow" for every miss, and a mature card's demoted box waits days.
            dueDate = ReviewSchedule.newDueDate(forBox: ReviewSchedule.newBox, from: date, calendar: calendar)
            return
        }

        // Practising ahead of schedule would otherwise push a card weeks out in one evening.
        guard wasDue else { return }
        box = ReviewSchedule.promote(box)
        dueDate = ReviewSchedule.newDueDate(forBox: box, from: date, calendar: calendar)
    }

    /// Explicit so cards saved before scheduling existed keep decoding.
    private enum CodingKeys: String, CodingKey {
        case id
        case question
        case answer
        case missCount
        case box
        case dueDate
        case lastReviewedAt
        case source
        case explanation
        case distractors
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        question = try container.decode(String.self, forKey: .question)
        answer = try container.decode(String.self, forKey: .answer)
        missCount = try container.decode(Int.self, forKey: .missCount)
        box = try container.decodeIfPresent(Int.self, forKey: .box) ?? ReviewSchedule.newBox
        dueDate = try container.decodeIfPresent(Date.self, forKey: .dueDate)
        lastReviewedAt = try container.decodeIfPresent(Date.self, forKey: .lastReviewedAt)
        source = try container.decodeIfPresent(CardSource.self, forKey: .source)
        explanation = try container.decodeIfPresent(String.self, forKey: .explanation)
        distractors = try container.decodeIfPresent([String].self, forKey: .distractors) ?? []
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(question, forKey: .question)
        try container.encode(answer, forKey: .answer)
        try container.encode(missCount, forKey: .missCount)
        try container.encode(box, forKey: .box)
        try container.encodeIfPresent(dueDate, forKey: .dueDate)
        try container.encodeIfPresent(lastReviewedAt, forKey: .lastReviewedAt)
        try container.encodeIfPresent(source, forKey: .source)
        try container.encodeIfPresent(explanation, forKey: .explanation)
        try container.encode(distractors, forKey: .distractors)
    }
}
