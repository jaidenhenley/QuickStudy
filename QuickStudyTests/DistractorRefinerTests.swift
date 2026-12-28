//
//  DistractorRefinerTests.swift
//  QuickStudyTests
//

import Testing
@testable import QuickStudy

struct DistractorRefinerTests {
    @Test func changedNumberIsNotAParaphrase() {
        let kept = DistractorRefiner.refine(
            ["roughly 3 percent", "roughly 50 percent", "about 97 percent"],
            answer: "roughly 97 percent",
            source: nil
        )
        #expect(kept == ["roughly 3 percent", "roughly 50 percent"])
    }

    @Test func sentenceIsRejectedWhenAnswerIsAPhrase() {
        let kept = DistractorRefiner.refine(
            ["The Third Estate bore the fiscal burden.", "the bourgeoisie and peasants"],
            answer: "the nobility and clergy",
            source: nil
        )
        #expect(kept == ["the bourgeoisie and peasants"])
    }

    private static let waterSource = """
    Most evaporation happens over the oceans, which hold about 97 percent of Earth's water. \
    Runoff is water that flows over the land into lakes and rivers. The sun provides the energy.
    """
    private static let waterExcerpt = "Most evaporation happens over the oceans, which hold about 97 percent of Earth's water."
    private static let waterAnswer = "Most evaporation happens over the oceans, which contain about 97 percent of Earth's water."

    @Test(arguments: [
        "Most evaporation happens over the oceans, which contain about 50 percent of Earth's water.",
        "Most evaporation happens over the land, which contains about 97 percent of Earth's water.",
        "Most evaporation happens over the lakes, which contain about 3 percent of Earth's water.",
    ])
    func oneChangedDetailIsKept(candidate: String) {
        let drafted = DistractorRefiner.refine(
            [candidate], answer: Self.waterAnswer, source: Self.waterSource, excerpt: Self.waterExcerpt
        )
        #expect(drafted == [candidate])

        // The quiz runs the stored options through the refiner again, without the document.
        let atQuizTime = DistractorRefiner.refine(
            [candidate], answer: Self.waterAnswer, source: nil, excerpt: Self.waterExcerpt
        )
        #expect(atQuizTime == [candidate])
    }

    @Test(arguments: [
        // The excerpt's own wording, so it is the right answer again.
        "Most evaporation happens over the oceans, which hold about 97 percent of Earth's water.",
        // A synonym the source never uses.
        "Most evaporation happens over the seas, which contain about 97 percent of Earth's water.",
        // The same words in another order.
        "About 97 percent of Earth's water, which the oceans contain, happens over most evaporation.",
    ])
    func rewordedAnswersAreStillRejected(candidate: String) {
        let kept = DistractorRefiner.refine(
            [candidate], answer: Self.waterAnswer, source: Self.waterSource, excerpt: Self.waterExcerpt
        )
        #expect(kept.isEmpty)
    }

    @Test func twoOptionsThatChangeDifferentDetailsAreBothKept() {
        let options = [
            "Most evaporation happens over the land, which contains about 97 percent of Earth's water.",
            "Most evaporation happens over the oceans, which contain about 50 percent of Earth's water.",
        ]
        let kept = DistractorRefiner.refine(
            options, answer: Self.waterAnswer, source: Self.waterSource, excerpt: Self.waterExcerpt
        )
        #expect(kept == options)
    }

    @Test func aMissingFinalPeriodIsRestored() {
        let kept = DistractorRefiner.refine(
            ["The cycle takes place in the root cells", "in the root cells of a plant"],
            answer: "The Calvin cycle occurs in the stroma.",
            source: nil
        )
        #expect(kept == ["The cycle takes place in the root cells."])
    }

    @Test(arguments: [
        ("The core is made of rock, which is incorrect because it includes liquid metal.", "The core is mostly iron and nickel."),
        ("Plates sink beneath each other at divergent boundaries, which is a misrepresentation.", "Plates move apart at divergent boundaries."),
        ("大名は一年おきに京都に住んだと誤解されることがある。", "大名は一年おきに江戸に住みました。"),
    ])
    func optionsThatSayTheyAreWrongAreRejected(candidate: String, answer: String) {
        #expect(DistractorRefiner.refine([candidate], answer: answer, source: nil).isEmpty)
    }

    @Test func aWordTheAnswerUsesItselfIsNotAGiveaway() {
        let candidate = "A misconception is a belief that sounds true but is false."
        let kept = DistractorRefiner.refine(
            [candidate], answer: "A misconception is a belief that turns out to be false.", source: nil
        )
        #expect(kept == [candidate])
    }

    @Test(arguments: [
        // The answer inside a longer sentence.
        ("The lithosphere is involved in transform boundaries, where plates slide past each other horizontally.",
         "Plates slide past each other horizontally."),
        // Part of the answer, so still true.
        ("A learned response fades.", "A learned response fades because the reinforcement stops."),
    ])
    func optionsThatAreStillCorrectAreRejected(candidate: String, answer: String) {
        #expect(DistractorRefiner.refine([candidate], answer: answer, source: nil).isEmpty)
    }

    @Test func anOptionThatChangesAFewWordsIsKept() {
        let candidate = "The reaction yields only water and no salt."
        let kept = DistractorRefiner.refine([candidate], answer: "The reaction produces water and a salt.", source: nil)
        #expect(kept == [candidate])
    }

    @Test func theCardsOwnSourceSentenceIsRejected() {
        let kept = DistractorRefiner.refine(
            [Self.waterExcerpt],
            answer: "Most evaporation takes place over the seas.",
            source: Self.waterSource,
            excerpt: Self.waterExcerpt
        )
        #expect(kept.isEmpty)
    }

    @Test func backfillSkipsAnswersOfADifferentKind() {
        let kept = DistractorRefiner.backfill(
            ["a severe fiscal crisis", "the nobility and clergy", "about 3 percent"],
            answer: "roughly 97 percent",
            existing: [],
            needed: 3
        )
        #expect(kept == ["about 3 percent"])
    }
}
