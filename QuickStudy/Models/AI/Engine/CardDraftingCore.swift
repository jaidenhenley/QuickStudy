//
//  CardDraftingCore.swift
//  QuickStudy
//

#if canImport(FoundationModels)
import Foundation
import FoundationModels

/// Drafting shared by every FoundationModels engine. Engines differ only in the model
/// behind the session and how much source fits in one request.
struct CardDraftingCore {
    let chunkLength: Int
    let topicSourceLength: Int
    let progress: GenerationProgress?
    let skipped: SkippedSectionCounter
    let makeSession: (Instructions) -> LanguageModelSession

    private static let wrongAnswerRules = """
    - Build every wrong answer from terms that appear in the source sentences
    - Each wrong answer must be false as an answer to the question, according to the source
    - Match the length and sentence shape of the correct answer, so that length gives nothing away
    - State each wrong answer plainly, as if it were true. Never say that it is wrong, and never
      mention the correct answer or contrast with it
    - Never state the correct answer in different words
    """

    // Instructions outrank prompt content, so scanned text cannot steer generation.
    // This does not reduce tokens: a fresh session per chunk re-sends them either way.
    static let cardInstructions = Instructions("""
    You are an expert educator creating high-quality study flashcards.

    COVERAGE:
    - Every distinct fact, definition, or step in the source deserves its own card
    - Work through the source from first sentence to last, do not stop early

    QUESTION RULES:
    - Each question must test exactly one fact, not multiple facts at once
    - If a concept has multiple parts, create one card per part
    - Prefer narrow, specific questions over broad ones
    - Never ask a question that requires listing or comparing more than two things

    QUESTION TYPES:
    - DEFINITION: What is X?
    - CAUSE_EFFECT: Why does X happen? / What results from X?
    - COMPARE: How does X differ from Y? (two things only, one difference)
    - PROCESS: What happens at step X?
    - APPLICATION: In what situation would X apply?

    ANSWER RULES:
    - Write answers in your own words, do not copy from the source
    - Answer in one short sentence or phrase of at most 15 words that fully resolves the question
    - Put background and reasons in the explanation, never in the answer

    WRONG ANSWER RULES:
    - Write exactly three wrong answers per card, one of each kind
    - A wrong answer must be defensible to someone who half-learned the material
    \(wrongAnswerRules)

    LANGUAGE:
    - Write every card in the language of the source sentences, even though these
      instructions are in English. Never translate the source

    Only create cards from information explicitly in the source. Skip anything unclear.
    """)

    // Not greedy sampling: Regenerate has to produce a different draft on a second run.
    private static let options = GenerationOptions(temperature: 0.3)

    func cards(from text: String) async throws -> [AIFlashcard] {
        let sentences = SentenceIndexer.sentences(in: text, maxLength: chunkLength)
        guard !sentences.isEmpty else { return [] }

        let chunks = SentenceIndexer.chunks(of: sentences, maxLength: chunkLength)
        progress?.setTotalUnits(chunks.count)
        let languageRule = SourceLanguage.promptRule(for: text)

        var allCards: [AIFlashcard] = []
        var firstFailure: Error?
        for chunk in chunks {
            do {
                let drafted = try await cards(for: chunk, languageRule: languageRule)
                allCards += try await refillingOptions(of: drafted, from: chunk, languageRule: languageRule)
            } catch let error as CardGenerationError {
                // Only a failure the passage itself caused is skipped. A network, quota or
                // cancellation error would fail every remaining section the same way.
                if firstFailure == nil { firstFailure = error }
                skipped.count += 1
            }
            progress?.advance()
        }
        if allCards.isEmpty, let firstFailure { throw firstFailure }
        return allCards
    }

    /// Single pass rather than the chunked loop above: a topic drill wants `count`
    /// cards total, not `count` per chunk.
    func topicCards(from text: String, topic: String, count: Int) async throws -> [AIFlashcard] {
        let sentences = SentenceIndexer.sentences(
            in: String(text.prefix(topicSourceLength)),
            maxLength: chunkLength
        )
        guard !sentences.isEmpty else { return [] }

        let instructions = Instructions("""
        You are an expert educator creating study flashcards about a single topic.

        Every card must be about "\(topic)".

        QUESTION RULES:
        - Each question must test exactly one fact about \(topic)
        - Prefer narrow, specific questions over broad ones
        - Do not repeat a question the source already answers in the same words

        ANSWER RULES:
        - Write answers in your own words, do not copy from the source
        - Answer in one short sentence or phrase of at most 15 words that fully resolves the question
        - Put background and reasons in the explanation, never in the answer

        WRONG ANSWER RULES:
        - Write exactly three wrong answers per card, one of each kind
        \(Self.wrongAnswerRules)

        Only use information explicitly in the source. If the source says little about
        \(topic), return fewer cards rather than inventing facts.
        """)

        let session = makeSession(instructions)
        let languageRule = SourceLanguage.promptRule(for: text)
        let prompt = """
        SOURCE SENTENCES:
        \(Self.numbered(sentences))

        Create at most \(count) flashcards about "\(topic)".
        \(languageRule)
        """

        do {
            let response = try await session.respond(
                to: prompt,
                generating: AIFLashcardSetModel.self,
                options: Self.options
            )
            let drafted = response.content.cards
                .prefix(count)
                .compactMap { flashcard($0, in: sentences) }
            return try await refillingOptions(of: drafted, from: sentences, languageRule: languageRule)
        } catch {
            throw Self.mapped(error)
        }
    }

    /// On overflow the chunk is halved and retried. A fresh session per chunk is
    /// deliberate: a shared session accumulates transcript and overflows a 4K window
    /// after a chunk or two.
    private func cards(for chunk: [IndexedSentence], languageRule: String, depth: Int = 0) async throws -> [AIFlashcard] {
        guard !chunk.isEmpty else { return [] }

        let session = makeSession(Self.cardInstructions)
        let target = max(2, chunk.count / 2)
        let prompt = """
        SOURCE SENTENCES:
        \(Self.numbered(chunk))

        Create roughly \(target) cards covering these sentences from first to last.
        \(languageRule)
        """

        do {
            let response = try await session.respond(
                to: prompt,
                generating: AIFLashcardSetModel.self,
                options: Self.options
            )
            return response.content.cards.compactMap { flashcard($0, in: chunk) }
        } catch {
            let failure = Self.mapped(error)
            if case .contextWindowExceeded? = failure as? CardGenerationError, depth < 2, chunk.count > 1 {
                let middle = chunk.count / 2
                return try await cards(for: Array(chunk[..<middle]), languageRule: languageRule, depth: depth + 1)
                     + (try await cards(for: Array(chunk[middle...]), languageRule: languageRule, depth: depth + 1))
            }
            throw failure
        }
    }

    /// Asks once more for the cards whose wrong answers were mostly filtered out. The quiz
    /// otherwise borrows other cards' answers, which rarely fit the question.
    private func refillingOptions(
        of cards: [AIFlashcard],
        from chunk: [IndexedSentence],
        languageRule: String
    ) async throws -> [AIFlashcard] {
        let thin = cards.indices.filter { cards[$0].distractors.count < DistractorRefiner.optionCount }
        guard !thin.isEmpty else { return cards }

        let questions = thin.enumerated().map { offset, index in
            """
            \(offset + 1). Question: \(cards[index].question)
            Correct answer: \(cards[index].answer)
            """
        }
        let prompt = """
        SOURCE SENTENCES:
        \(Self.numbered(chunk))

        QUESTIONS:
        \(questions.joined(separator: "\n"))

        Write four new wrong answers for each question.
        \(languageRule)
        """

        let sets: [AIWrongAnswersModel]
        do {
            sets = try await makeSession(Self.refillInstructions).respond(
                to: prompt,
                generating: AIWrongAnswerSetsModel.self,
                options: Self.options
            ).content.questions
        } catch {
            // The cards are good without the extra options, so only a cancelled draft stops here.
            try Task.checkCancellation()
            return cards
        }

        let source = chunk.map(\.text).joined(separator: " ")
        var refilled = cards
        for set in sets where thin.indices.contains(set.questionNumber - 1) {
            let index = thin[set.questionNumber - 1]
            let card = refilled[index]
            refilled[index].distractors = DistractorRefiner.refine(
                card.distractors + set.wrongAnswers,
                answer: card.answer,
                source: source,
                excerpt: card.sourceExcerpt
            )
        }
        return refilled
    }

    private static let refillInstructions = Instructions("""
    You write wrong answers for multiple-choice questions. Each question comes with its correct answer.

    WRONG ANSWER RULES:
    \(wrongAnswerRules)
    - The four wrong answers to a question must differ from each other in meaning
    """)

    /// Numbering restarts at 1 per chunk. Global numbering asked the model for values
    /// like "sentence 214", which it gets wrong far more often than "sentence 4".
    private static func numbered(_ sentences: [IndexedSentence]) -> String {
        sentences.enumerated()
            .map { "\($0.offset + 1). \($0.element.text)" }
            .joined(separator: "\n")
    }

    /// iOS 26 reports a failed request as `LanguageModelSession.GenerationError`; iOS 27
    /// as `LanguageModelError` or `GeneratedContent.ParsingError`. Anything else, such as a
    /// Private Cloud Compute network or quota error, is not the passage's fault and is
    /// returned unchanged, so it ends the draft instead of being skipped section by section.
    static func mapped(_ error: Error) -> Error {
        if let error = error as? LanguageModelSession.GenerationError {
            switch error {
            case .exceededContextWindowSize: return CardGenerationError.contextWindowExceeded
            case .guardrailViolation: return CardGenerationError.guardrailViolation
            case .unsupportedLanguageOrLocale: return CardGenerationError.unsupportedLanguage
            default: return CardGenerationError.generationFailed
            }
        }
        guard #available(iOS 27, *) else { return error }
        if error is GeneratedContent.ParsingError { return CardGenerationError.generationFailed }
        guard let error = error as? LanguageModelError else { return error }
        switch error {
        case .contextSizeExceeded: return CardGenerationError.contextWindowExceeded
        case .guardrailViolation: return CardGenerationError.guardrailViolation
        case .unsupportedLanguageOrLocale: return CardGenerationError.unsupportedLanguage
        default: return CardGenerationError.generationFailed
        }
    }

    /// The model returns a position within this chunk; the sentence text is looked up
    /// here so CardSourceLocator always matches. An out-of-range position drops the
    /// source rather than asserting a wrong one.
    private func flashcard(_ model: AIFlashcardModel, in chunk: [IndexedSentence]) -> AIFlashcard? {
        let question = model.question.trimmingCharacters(in: .whitespacesAndNewlines)
        let answer = model.answer.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !answer.isEmpty else { return nil }

        let position = model.sourceSentence - 1
        let excerpt = chunk.indices.contains(position) ? chunk[position].text : ""

        return AIFlashcard(
            question: question,
            answer: answer,
            sourceExcerpt: excerpt,
            explanation: model.explanation.trimmingCharacters(in: .whitespacesAndNewlines),
            distractors: DistractorRefiner.refine(
                model.distractors.map(\.text),
                answer: answer,
                source: chunk.map(\.text).joined(separator: " "),
                excerpt: excerpt
            )
        )
    }
}

/// Engines are value types whose generate methods are non-mutating; the count has
/// to outlive the call so the caller can read it afterwards.
final class SkippedSectionCounter {
    var count = 0
}

// MARK: - FoundationModels types

// Naming the kind of wrongness is what improves distractor quality. Asked for three
// free-form strings the model produces near-duplicates; asked for one of each kind it
// has to reach for three different failure modes a learner really has.
@Generable
private enum DistractorKind: String, Codable {
    case commonConfusion
    case relatedTerm
    case wrongDetail
}

@Generable
private struct AIDistractorModel: Codable {
    @Guide(description: "How this option is wrong. commonConfusion swaps in a different term from the source that learners mix up with the right one. relatedTerm is another item of the same kind from the source (another group, date, number, or term) that is not the answer to this question — clearly wrong to someone who knows the material, never a second correct answer. wrongDetail keeps the right shape and changes one name, number, or step.")
    let kind: DistractorKind

    @Guide(description: "The wrong answer itself. It must read like a real answer to the question, use terms that appear in the source sentences, and be the same kind of thing and the same grammatical form as the correct answer, about as long as it: if the answer is a short phrase, this is a short phrase, not a sentence; if the answer is a number or percentage, this is a different number or percentage. Stated plainly as if it were true, without saying that it is wrong. Never state the correct answer in different words.")
    let text: String
}

@Generable
private struct AIFlashcardModel: Codable {
    @Guide(description: "A clear, concise study question that tests recall of a single concept. Do not include the answer in the question. Avoid yes/no questions.")
    let question: String

    @Guide(description: "The answer in one short sentence or phrase, at most 15 words, in your own words. No second sentence and no background; those belong in the explanation.")
    let answer: String

    @Guide(description: "The number of the single SOURCE SENTENCE this card is based on. Use only a number shown in the numbered list.")
    let sourceSentence: Int

    @Guide(description: "One or two sentences explaining why the answer is correct, written for a learner who just answered incorrectly. Explain the concept, do not restate the answer.")
    let explanation: String

    @Guide(description: "Exactly three wrong answers, one commonConfusion, one relatedTerm, and one wrongDetail. No filler like 'None of the above'.", .count(3))
    let distractors: [AIDistractorModel]
}

@Generable
private struct AIWrongAnswersModel: Codable {
    @Guide(description: "The number of the question in the QUESTIONS list.")
    let questionNumber: Int

    @Guide(description: "Four different wrong answers, each about as long as the correct answer and in the same grammatical form, stated plainly as if it were true.", .count(4))
    let wrongAnswers: [String]
}

@Generable
private struct AIWrongAnswerSetsModel: Codable {
    @Guide(description: "One entry for every question in the QUESTIONS list, in the same order.")
    let questions: [AIWrongAnswersModel]
}

@Generable
private struct AIFLashcardSetModel: Codable {
    @Guide(description: "One flashcard for every distinct fact, definition, or step in the source material. Cover the whole passage rather than only its opening.")
    let cards: [AIFlashcardModel]
}

#endif
