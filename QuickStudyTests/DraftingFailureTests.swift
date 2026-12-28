//
//  DraftingFailureTests.swift
//  QuickStudyTests
//

#if canImport(FoundationModels)
import Foundation
import FoundationModels
import Synchronization
import Testing
@testable import QuickStudy

/// iOS 27 reports model failures with new error types. A section the model refuses or
/// cannot fit has to be skipped or halved, never end the whole draft.
struct DraftingFailureTests {
    private static let notes = (1...8)
        .map { "Sentence \($0) explains one fact about the water cycle in plain words." }
        .joined(separator: " ")

    @available(iOS 27, *)
    private static func core(failing kind: FailingModel.Kind, log: CallLog, chunkLength: Int = 150) -> CardDraftingCore {
        let model = FailingModel(configuration: .init(kind: kind, log: log))
        return CardDraftingCore(
            chunkLength: chunkLength,
            topicSourceLength: 2_000,
            progress: nil,
            skipped: SkippedSectionCounter()
        ) { LanguageModelSession(model: model, instructions: $0) }
    }

    @available(iOS 27, *)
    @Test func aRefusedSectionIsSkippedRatherThanEndingTheDraft() async {
        let core = Self.core(failing: .refusal, log: CallLog())
        let chunks = SentenceIndexer.chunks(
            of: SentenceIndexer.sentences(in: Self.notes, maxLength: core.chunkLength),
            maxLength: core.chunkLength
        )
        #expect(chunks.count > 1)

        let error = await #expect(throws: CardGenerationError.self) { try await core.cards(from: Self.notes) }

        guard case .generationFailed? = error else { Issue.record("Got \(String(describing: error))"); return }
        #expect(core.skipped.count == chunks.count)
    }

    @available(iOS 27, *)
    @Test func anOverflowingSectionIsHalvedBeforeItIsSkipped() async {
        let log = CallLog()
        let core = Self.core(failing: .contextSizeExceeded, log: log, chunkLength: 2_000)

        let error = await #expect(throws: CardGenerationError.self) { try await core.cards(from: Self.notes) }

        guard case .contextWindowExceeded? = error else { Issue.record("Got \(String(describing: error))"); return }
        // The whole section, then its first half, then that half's first half, which is as far as halving goes.
        #expect(log.count == 3)
        #expect(core.skipped.count == 1)
    }

    @available(iOS 27, *)
    @Test func aRefusedTopicDrillReportsTheAppsOwnError() async {
        let core = Self.core(failing: .refusal, log: CallLog())

        let error = await #expect(throws: CardGenerationError.self) {
            try await core.topicCards(from: Self.notes, topic: "evaporation", count: 3)
        }

        guard case .generationFailed? = error else { Issue.record("Got \(String(describing: error))"); return }
    }

    @available(iOS 27, *)
    @Test func eachModelErrorBecomesTheMatchingAppError() {
        let guardrail = CardDraftingCore.mapped(FailingModel.Kind.guardrailViolation.error)
        let language = CardDraftingCore.mapped(FailingModel.Kind.unsupportedLanguage.error)
        let parsing = CardDraftingCore.mapped(GeneratedContent.ParsingError(rawContent: "{", underlyingError: nil, debugDescription: ""))

        guard case .guardrailViolation? = guardrail as? CardGenerationError else { Issue.record("Got \(guardrail)"); return }
        guard case .unsupportedLanguage? = language as? CardGenerationError else { Issue.record("Got \(language)"); return }
        guard case .generationFailed? = parsing as? CardGenerationError else { Issue.record("Got \(parsing)"); return }
    }

    @Test func anErrorTheSectionDidNotCausePassesThrough() {
        let mapped = CardDraftingCore.mapped(URLError(.notConnectedToInternet))

        #expect((mapped as? URLError)?.code == .notConnectedToInternet)
    }
}

final class CallLog: Sendable, Hashable {
    private let calls = Mutex(0)

    var count: Int { calls.withLock { $0 } }

    func record() { calls.withLock { $0 += 1 } }

    static func == (lhs: CallLog, rhs: CallLog) -> Bool { lhs === rhs }

    func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }
}

/// Fails every request the way the system model does on iOS 27.
@available(iOS 27, *)
struct FailingModel: LanguageModel {
    enum Kind: Hashable, Sendable {
        case refusal, contextSizeExceeded, guardrailViolation, unsupportedLanguage

        var error: LanguageModelError {
            switch self {
            case .refusal:
                .refusal(.init(explanation: "", debugDescription: ""))
            case .contextSizeExceeded:
                .contextSizeExceeded(.init(contextSize: 4_096, tokenCount: 5_000, debugDescription: ""))
            case .guardrailViolation:
                .guardrailViolation(.init(debugDescription: ""))
            case .unsupportedLanguage:
                .unsupportedLanguageOrLocale(.init(languageCode: Locale.LanguageCode("xx"), debugDescription: ""))
            }
        }
    }

    struct Executor: LanguageModelExecutor {
        struct Configuration: Hashable, Sendable {
            let kind: Kind
            let log: CallLog
        }

        let configuration: Configuration

        init(configuration: Configuration) throws {
            self.configuration = configuration
        }

        func prewarm(model: FailingModel, transcript: Transcript) {}

        nonisolated(nonsending) func respond(
            to request: LanguageModelExecutorGenerationRequest,
            model: FailingModel,
            streamingInto channel: LanguageModelExecutorGenerationChannel
        ) async throws {
            configuration.log.record()
            throw configuration.kind.error
        }
    }

    let configuration: Executor.Configuration

    var capabilities: LanguageModelCapabilities { LanguageModelCapabilities([.guidedGeneration]) }
    var executorConfiguration: Executor.Configuration { configuration }
}
#endif
