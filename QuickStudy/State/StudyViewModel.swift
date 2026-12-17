//
//  StudyViewModel.swift
//  QuickStudy
//
//  Created by Jaiden Henley on 1/24/26.
//

import Foundation
import NaturalLanguage
import OSLog
import UIKit

private let logger = Logger(
    subsystem: Bundle.main.bundleIdentifier ?? "com.henley.jaiden.QuickStudy",
    category: "StudyViewModel"
)

@Observable
class StudyViewModel {
    // MARK: - Settings
    private static let demoModeKey = "demoModeEnabled"
    private static let spellCheckKey = "qs_spellCheckEnabled"

    var demoModeEnabled: Bool = UserDefaults.standard.bool(forKey: StudyViewModel.demoModeKey) {
        didSet {
            UserDefaults.standard.set(demoModeEnabled, forKey: Self.demoModeKey)
            applyDemoMode()
        }
    }

    var isSpellCheckEnabled: Bool = UserDefaults.standard.object(forKey: StudyViewModel.spellCheckKey) as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(isSpellCheckEnabled, forKey: Self.spellCheckKey)
        }
    }
    
    let aiSettings: AISettings
    let store: StoreController
    let analytics: AnalyticsRecorder
    let generationProgress = GenerationProgress()

    /// Suggestion top-ups only ever draft on this iPhone, so without a local model there
    /// is nothing to offer.
    var canGenerateSuggestions: Bool { AIController.isOnDeviceModelAvailable }

    var userSetCount: Int { savedSets.filter { !$0.isDemo }.count }

    // MARK: - Published state
   var document: StudyDocument? = nil
   var flashcards: [StudyCard] = []
   var isGenerating: Bool = false
   var isHandwritingMode: Bool = false
   var isUltraHandwritingMode: Bool = true
   private(set) var lastGenerationWasTruncated = false
   private(set) var lastGenerationProvenance: GenerationProvenance?
   var generationErrorMessage: String? = nil
   var generationErrorCode: String? = nil
   var savedSets: [StudySet] = []
   var activeSetID: UUID? = nil

    @ObservationIgnored private var hasUnsavedChanges = false

    init(aiSettings: AISettings, store: StoreController, analytics: AnalyticsRecorder) {
        self.aiSettings = aiSettings
        self.store = store
        self.analytics = analytics
        loadSavedSets()
    }

    func dueCards(asOf date: Date = Date(), calendar: Calendar = .current) -> [StudyCard] {
        savedSets
            .flatMap(\.cards)
            .filter { $0.isDue(asOf: date, calendar: calendar) }
    }

    /// What one session asks, so a week away or a long import never opens as a wall of cards.
    static let sessionSize = 20
    private static let drillSize = 10

    /// Missed cards first, then the longest overdue. New cards have no due date and come last,
    /// in the order they appear in their set.
    func sessionCards(asOf date: Date = Date(), calendar: Calendar = .current) -> [StudyCard] {
        let ordered = dueCards(asOf: date, calendar: calendar).enumerated().sorted { first, second in
            if first.element.missCount != second.element.missCount {
                return first.element.missCount > second.element.missCount
            }
            let firstDue = first.element.dueDate ?? .distantFuture
            let secondDue = second.element.dueDate ?? .distantFuture
            return firstDue == secondDue ? first.offset < second.offset : firstDue < secondDue
        }
        return ordered.prefix(Self.sessionSize).map(\.element)
    }

    /// The most-missed cards across the library, opening on the one the user tapped.
    func drillCards(startingWith cardID: UUID) -> [StudyCard] {
        let missed = savedSets.flatMap(\.cards)
            .filter { $0.missCount > 0 }
            .sorted { $0.missCount > $1.missCount }
        guard let first = missed.first(where: { $0.id == cardID }) else { return [] }
        return [first] + missed.filter { $0.id != cardID }.prefix(Self.drillSize - 1)
    }

    func loadTodaySession(asOf date: Date = Date(), calendar: Calendar = .current) {
        flashcards = sessionCards(asOf: date, calendar: calendar)
    }

    func card(for cardID: UUID) -> StudyCard? {
        savedSets.lazy.compactMap { $0.cards.first { $0.id == cardID } }.first
    }

    func isUserSet(_ setID: UUID) -> Bool {
        savedSets.contains { $0.id == setID && !isDemoSet($0) }
    }

    func box(for cardID: UUID) -> Int? {
        card(for: cardID)?.box
    }

    /// Undo puts back the card exactly as it was before the answer. Recomputing the due
    /// date from the box would push it to a later day than the one it was due on.
    func restoreScheduling(from snapshot: StudyCard) {
        guard let setIndex = savedSets.firstIndex(where: { $0.cards.contains { $0.id == snapshot.id } }),
              let cardIndex = savedSets[setIndex].cards.firstIndex(where: { $0.id == snapshot.id }) else { return }
        savedSets[setIndex].cards[cardIndex].box = snapshot.box
        savedSets[setIndex].cards[cardIndex].missCount = snapshot.missCount
        savedSets[setIndex].cards[cardIndex].dueDate = snapshot.dueDate
        savedSets[setIndex].cards[cardIndex].lastReviewedAt = snapshot.lastReviewedAt

        if let workingIndex = flashcards.firstIndex(where: { $0.id == snapshot.id }) {
            flashcards[workingIndex] = savedSets[setIndex].cards[cardIndex]
        }

        hasUnsavedChanges = true
    }

    /// Questions carry their set, source and box so nothing has to be looked back up mid-session.
    func sessionQuestions(for cards: [StudyCard]) -> [QuizQuestion] {
        cards.compactMap { card in
            guard let set = savedSets.first(where: { $0.cards.contains { $0.id == card.id } }) else { return nil }

            var wrong = DistractorRefiner.refine(
                card.distractors,
                answer: card.answer,
                source: nil,
                excerpt: card.source?.excerpt
            )

            if wrong.count < 3 {
                // Cards from before distractors existed, and cards whose options were
                // refined away. Same page first, then same set: topical neighbours make
                // better wrong answers than random ones.
                let samePage = set.cards.filter {
                    $0.id != card.id && $0.source?.page != nil && $0.source?.page == card.source?.page
                }
                let pool = (samePage + set.cards.filter { $0.id != card.id }).map(\.answer)
                wrong += DistractorRefiner.backfill(
                    pool, answer: card.answer, existing: wrong, needed: 3 - wrong.count
                )
            }

            if wrong.count < 3 {
                let library = savedSets.flatMap(\.cards).map(\.answer).shuffled()
                wrong += DistractorRefiner.backfill(
                    library, answer: card.answer, existing: wrong, needed: 3 - wrong.count
                )
            }

            // The quality filters can still empty the pool for an unusual answer. Four
            // weak options beat two good ones, so this stage accepts anything that is
            // not a duplicate.
            if wrong.count < 3 {
                let library = savedSets.flatMap(\.cards).map(\.answer).shuffled()
                wrong += DistractorRefiner.pad(
                    library, answer: card.answer, existing: wrong, needed: 3 - wrong.count
                )
            }

            var choices = [card.answer] + wrong.prefix(3)
            if choices.count < 2 { choices.append(String(localized: "Not applicable")) }
            choices.shuffle()

            return QuizQuestion(
                cardID: card.id,
                setID: set.id,
                prompt: card.question,
                choices: choices,
                correctIndex: choices.firstIndex(of: card.answer) ?? 0,
                explanation: card.explanation ?? card.answer,
                source: card.source,
                setTitle: set.title,
                boxBefore: card.box
            )
        }
    }

    /// Session cards come from many sets, so the answer is written back by card id.
    func recordAnswer(for cardID: UUID, correct: Bool, on date: Date = Date()) {
        guard let setIndex = savedSets.firstIndex(where: { set in
            set.cards.contains { $0.id == cardID }
        }), let cardIndex = savedSets[setIndex].cards.firstIndex(where: { $0.id == cardID }) else {
            return
        }

        savedSets[setIndex].cards[cardIndex].recordAnswer(correct: correct, on: date)
        savedSets[setIndex].updatedAt = date

        if let workingIndex = flashcards.firstIndex(where: { $0.id == cardID }) {
            flashcards[workingIndex] = savedSets[setIndex].cards[cardIndex]
        }

        hasUnsavedChanges = true
    }

    /// Structural edits (save, rename, delete) still write immediately — they are rare
    /// and user-initiated. Only per-answer churn is deferred, since each write re-encodes
    /// the entire library including every document's source text.
    func flushPendingChanges() {
        guard hasUnsavedChanges else { return }
        saveSavedSets()
    }

    // MARK: - Persistence
    private let libraryFile = JSONFile(named: "SavedSets.json")
    private(set) var libraryIssue: PersistenceIssue?
    var isLibraryIssuePresented = false

    var libraryIssueMessage: String {
        switch libraryIssue {
        case .corrupt:
            String(localized: "Your saved sets couldn't be read, so QuickStudy started a new library. A copy of the original was kept on this iPhone.")
        case .unreadable:
            String(localized: "Your saved sets couldn't be opened right now. Changes won't be saved until you restart QuickStudy.")
        case nil:
            ""
        }
    }

    private let spellCheckIgnoreList: Set<String> = [
        "swift",
        "swiftui",
        "uikit",
        "xcode",
        "ios",
        "ipad",
        "macos",
        "ocr",
        "quiz",
        "flashcard",
        "flashcards"
    ]
    
    
    // MARK: - Scan + generate
    @MainActor
    /// One line per sentence. Pasted notes arrive as a single paragraph, one line, and a
    /// card's source would otherwise cover the whole paste instead of its own sentences.
    static func sentenceLines(_ line: String) -> [String] {
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = line
        let sentences = tokenizer.tokens(for: line.startIndex..<line.endIndex)
            .map { line[$0].trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        return sentences.count > 1 ? sentences : [line]
    }

    func makeDraft(
        from extracted: ExtractedDocument,
        title: String,
        sourceType: StudySourceType
    ) async -> DraftSet? {
        var allLines: [String] = []
        var pageBreaks: [Int] = []

        for page in extracted.pages {
            pageBreaks.append(allLines.count)
            var working = isSpellCheckEnabled ? spellCorrect(page) : page.text
            if isHandwritingMode,
               let repaired = await contextCorrect(
                   working,
                   candidateLines: page.candidates.isEmpty ? nil : page.candidates
               ) {
                working = repaired
            }
            allLines.append(contentsOf: normalizeOCRLines(working).flatMap(Self.sentenceLines))
        }

        let document = StudyDocument(
            title: title,
            lines: allLines,
            pageBreaks: sourceType == .paste ? nil : pageBreaks
        )
        let cards = await generateCards(for: document, countsAgainstAllowance: true)
        guard !cards.isEmpty else { return nil }

        // A PDF's file name is usually meaningful; the generic "Pasted Notes" and
        // "Scanned Document" titles never are.
        let suggestedTitle = sourceType == .pdf ? title : (SetTitleSuggester.title(from: allLines) ?? title)

        return DraftSet(
            title: suggestedTitle,
            document: document,
            cards: cards,
            sourceType: sourceType,
            wasTruncated: lastGenerationWasTruncated,
            provenance: lastGenerationProvenance
        )
    }

    /// Regenerate re-rolls the same document, so it does not spend another generation.
    @MainActor
    func generateCards(for document: StudyDocument, countsAgainstAllowance: Bool) async -> [StudyCard] {
        isGenerating = true
        defer { isGenerating = false }
        generationErrorMessage = nil
        generationErrorCode = nil

        let text = document.lines.joined(separator: "\n")
        lastGenerationWasTruncated = false
        lastGenerationProvenance = nil

        do {
            let engines = try AIController.makeGenerators(
                settings: aiSettings,
                store: store,
                sourceLength: text.utf16.count,
                progress: generationProgress
            )
            return try await draft(text: text, document: document, trying: engines[...], countsAgainstAllowance: countsAgainstAllowance)
        } catch {
            logger.error("AI generation failed: \(String(describing: type(of: error))) — \(error.localizedDescription)")
            generationErrorMessage = Self.message(for: error)
            generationErrorCode = Self.code(for: error)
            return []
        }
    }

    @MainActor
    private func draft(
        text: String,
        document: StudyDocument,
        trying engines: ArraySlice<any CardGenerating>,
        countsAgainstAllowance: Bool
    ) async throws -> [StudyCard] {
        guard let engine = engines.first else { throw CardGenerationError.deviceNotEligible }
        do {
            return try await draft(text: text, document: document, engine: engine, countsAgainstAllowance: countsAgainstAllowance)
        } catch {
            if engine.provenance.engine == .cloud, !store.isPro, AIController.spendsFreeHostedGeneration(error) {
                store.markFreeHostedGenerationUsed()
            }
            guard engines.count > 1, !Task.isCancelled,
                  AIController.movesOn(after: error, from: engine.provenance.engine, isPro: store.isPro) else { throw error }
            logger.notice("Generation failed on \(engine.provenance.engine.rawValue, privacy: .public); trying the next engine.")
            return try await draft(text: text, document: document, trying: engines.dropFirst(), countsAgainstAllowance: countsAgainstAllowance)
        }
    }

    @MainActor
    private func draft(
        text: String,
        document: StudyDocument,
        engine: any CardGenerating,
        countsAgainstAllowance: Bool
    ) async throws -> [StudyCard] {
        let startedAt = Date()
        generationProgress.begin(
            expectedSeconds: engine.expectedSeconds,
            engine: engine.provenance.engine
        )
        defer { generationProgress.end() }
        let cards = try await CardGenerator.generateAI(from: text, document: document, engine: engine)
        try Task.checkCancellation()
        lastGenerationWasTruncated = engine.skippedSourceSections > 0
        lastGenerationProvenance = engine.provenance
        if countsAgainstAllowance && engine.countsAgainstAllowance && !store.isPro { GenerationAllowance.recordGeneration() }
        analytics.record(.firstGenerationCompleted(durationBucket: Self.durationBucket(since: startedAt)))
        return cards
    }

    /// 0: under 5s, 1: under 10s, 2: under 20s, 3: under 45s, 4: slower.
    private static func durationBucket(since start: Date, now: Date = Date()) -> Int {
        switch now.timeIntervalSince(start) {
        case ..<5: return 0
        case ..<10: return 1
        case ..<20: return 2
        case ..<45: return 3
        default: return 4
        }
    }

    /// An unrecognised error type used to render as QS-503, indistinguishable from a real
    /// generation failure. The suffix names the type so a report points at the cause.
    private static func code(for error: Error) -> String {
        if let known = error as? CardGenerationError { return known.code }
        let bridged = error as NSError
        let domain = bridged.domain.split(separator: ".").last.map(String.init) ?? bridged.domain
        return CardGenerationError.unexpected("\(domain)-\(bridged.code)").code
    }

    /// A raw URLError description is not user-facing copy.
    private static func message(for error: Error) -> String {
        (error as? CardGenerationError)?.errorDescription
            ?? String(localized: "Couldn't draft cards from this. Try a different source.")
    }

    @MainActor
    func generateSuggestedCards(for setID: UUID, topic: String, count: Int) async {
        guard let index = savedSets.firstIndex(where: { $0.id == setID }) else { return }

        isGenerating = true
        defer { isGenerating = false }
        generationErrorMessage = nil
        generationErrorCode = nil

        let sourceText = savedSets[index].document.lines.joined(separator: "\n")

        do {
            let engine = try AIController.makeOnDeviceGenerator()
            let cards = try await CardGenerator.generateTopicCards(
                from: sourceText,
                document: savedSets[index].document,
                topic: topic,
                count: count,
                engine: engine
            )
            guard !cards.isEmpty else {
                generationErrorMessage = String(localized: "Couldn't find enough about \(topic) in this set to make new cards.")
                generationErrorCode = "QS-506"
                return
            }
            savedSets[index].cards.append(contentsOf: cards)
            savedSets[index].updatedAt = Date()
            if engine.countsAgainstAllowance && !store.isPro { GenerationAllowance.recordGeneration() }
            saveSavedSets()
        } catch {
            generationErrorMessage = Self.message(for: error)
            generationErrorCode = Self.code(for: error)
        }
    }

    // MARK: - Quiz helpers

    @MainActor
    private func contextCorrect(_ text: String, candidateLines: [[String]]?) async -> String? {
#if canImport(FoundationModels)
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let lines = text.components(separatedBy: .newlines)
        let fallbackCandidates = lines.map { [$0] }
        let allCandidates = candidateLines ?? fallbackCandidates
        let lineCount = min(lines.count, allCandidates.count)
        guard lineCount > 0 else { return nil }

        let chunkSize = isUltraHandwritingMode ? 8 : 20
        var correctedChunks: [String] = []
        let engine = OnDeviceCardGenerationEngine()

        for start in stride(from: 0, to: lineCount, by: chunkSize) {
            let end = min(start + chunkSize, lineCount)
            let lineSlice = Array(lines[start..<end])
            let candidateSlice = Array(allCandidates[start..<end])

            do {
                let corrected = try await engine.repairOCR(lines: lineSlice, candidates: candidateSlice)
                if let accepted = validatedCorrection(originalLines: lineSlice, correctedText: corrected) {
                    correctedChunks.append(accepted)
                } else {
                    correctedChunks.append(lineSlice.joined(separator: "\n"))
                }
            } catch {
                correctedChunks.append(lineSlice.joined(separator: "\n"))
            }
        }

        return correctedChunks.joined(separator: "\n")
#else
        return nil
#endif
    }

    func validatedCorrection(originalLines: [String], correctedText: String) -> String? {
        let correctedLines = correctedText.components(separatedBy: .newlines)
        guard correctedLines.count == originalLines.count else { return nil }

        let trimmedOriginal = originalLines.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        let trimmedCorrected = correctedLines.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }

        let nonEmptyOriginal = trimmedOriginal.filter { !$0.isEmpty }
        let nonEmptyCorrected = trimmedCorrected.filter { !$0.isEmpty }
        if nonEmptyCorrected.count < max(1, nonEmptyOriginal.count / 2) {
            return nil
        }

        let uniqueCount = Set(trimmedCorrected).count
        if uniqueCount < max(2, trimmedCorrected.count / 3) {
            return nil
        }

        var repeatedRun = 1
        for index in 1..<trimmedCorrected.count {
            if trimmedCorrected[index] == trimmedCorrected[index - 1] {
                repeatedRun += 1
                if repeatedRun >= 3 { return nil }
            } else {
                repeatedRun = 1
            }
        }

        return correctedLines.joined(separator: "\n")
    }

    // MARK: - Spell check

    /// Only OCR output is corrected, and only towards a word Vision itself considered for
    /// that line. Typed and PDF text is already what the author wrote; the checker's first
    /// guess for a technical term ("cristae" to "Crest") is usually wrong.
    @MainActor
    func spellCorrect(_ page: ExtractedDocument.Page) -> String {
        guard !page.candidates.isEmpty else { return page.text }

        // The page's own language, not the iPhone's: an English dictionary rewrites a
        // Spanish page. A language without a dictionary is left as Vision read it.
        guard let language = Self.spellCheckLanguage(for: page.text) else { return page.text }
        let checker = UITextChecker()

        // Keyed by the recognised text rather than by index: trimming the page text can
        // drop leading empty lines and shift the indices.
        var alternatives: [String: Set<String>] = [:]
        for lineCandidates in page.candidates {
            guard let recognised = lineCandidates.first else { continue }
            let key = recognised.trimmingCharacters(in: .whitespacesAndNewlines)
            alternatives[key, default: []].formUnion(lineCandidates.flatMap { Self.words(in: $0) })
        }

        return page.text
            .components(separatedBy: .newlines)
            .map { line in
                let allowed = alternatives[line.trimmingCharacters(in: .whitespacesAndNewlines)] ?? []
                return spellCorrectLine(line, allowedGuesses: allowed, checker: checker, language: language)
            }
            .joined(separator: "\n")
    }

    static func spellCheckLanguage(for text: String) -> String? {
        guard let code = SourceLanguage.dominant(in: text)?.rawValue else { return nil }
        let available = UITextChecker.availableLanguages
        if available.contains(code) { return code }
        let preferredRegion = Locale.current.region?.identifier
        let matches = available.filter { $0.split(separator: "_").first.map(String.init) == code }
        return matches.first { $0.hasSuffix("_\(preferredRegion ?? "")") } ?? matches.first
    }

    private static func words(in text: String) -> [String] {
        text.lowercased()
            .components(separatedBy: CharacterSet.letters.inverted)
            .filter { !$0.isEmpty }
    }

    @MainActor
    func spellCorrectLine(
        _ line: String,
        allowedGuesses: Set<String>,
        checker: UITextChecker,
        language: String
    ) -> String {
        var corrected = line
        var offset = 0

        while offset < corrected.utf16.count {
            let range = NSRange(location: offset, length: corrected.utf16.count - offset)
            let misspelledRange = checker.rangeOfMisspelledWord(
                in: corrected,
                range: range,
                startingAt: offset,
                wrap: false,
                language: language
            )

            if misspelledRange.location == NSNotFound {
                break
            }

            let word = (corrected as NSString).substring(with: misspelledRange)
            if shouldIgnoreWord(word) {
                offset = misspelledRange.location + misspelledRange.length
                continue
            }

            if let guesses = checker.guesses(forWordRange: misspelledRange, in: corrected, language: language),
               let bestGuess = guesses.first(where: { allowedGuesses.contains($0.lowercased()) }) {
                corrected = (corrected as NSString).replacingCharacters(in: misspelledRange, with: bestGuess)
                offset = misspelledRange.location + bestGuess.utf16.count
            } else {
                offset = misspelledRange.location + misspelledRange.length
            }
        }

        return corrected
    }

    func shouldIgnoreWord(_ word: String) -> Bool {
        let trimmed = word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }

        let normalized = trimmed.lowercased()
        if spellCheckIgnoreList.contains(normalized) {
            return true
        }

        return trimmed.rangeOfCharacter(from: .decimalDigits) != nil
    }

    func normalizeOCRLines(_ rawText: String) -> [String] {
        let pieces = rawText.components(separatedBy: .newlines)
        var rawLines: [String] = []
        rawLines.reserveCapacity(pieces.count)

        for piece in pieces {
            let trimmed = piece.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                rawLines.append(trimmed)
            }
        }

        if rawLines.isEmpty {
            return []
        }

        var shortLineCount = 0
        for line in rawLines where line.count <= 2 {
            shortLineCount += 1
        }

        if shortLineCount * 3 >= rawLines.count {
            let combined = rawLines.joined(separator: " ")
            let cleaned = combined.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            return [cleaned]
        }

        return rawLines
    }

    // MARK: - Saved sets
    func loadSavedSets() {
        switch libraryFile.load([StudySet].self) {
        case .loaded(let sets):
            savedSets = sets
        case .missing:
            savedSets = []
        case .failed(let issue):
            savedSets = []
            libraryIssue = issue
            isLibraryIssuePresented = true
        }
        ensurePresetSet()
        applyDemoMode()
    }

    func ensurePresetSet() {
        if savedSets.isEmpty {
            if demoModeEnabled {
                seedDemoSetsIfNeeded()
            }
            return
        }

        let hasOldDemo = savedSets.count == 1 && savedSets.first?.title == "SwiftUI/SpriteKit Demo"
        if hasOldDemo {
            savedSets.removeAll()
            if demoModeEnabled {
                seedDemoSetsIfNeeded()
            }
        }
    }

    private func seedDemoSetsIfNeeded() {
        // Seeded once and then left alone so studying the sample keeps its progress. The
        // document is compared rather than the set title because the user can rename the
        // set; a changed sample (or the four pre-2.0 ones) is replaced.
        let existing = savedSets.filter { isDemoSet($0) }
        if existing.count == 1,
           existing[0].document.title == DemoData.set.title,
           existing[0].document.lines == DemoData.set.lines {
            return
        }
        savedSets.removeAll { isDemoSet($0) }

        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let spec = DemoData.set

        let cards = spec.cards.map { card in
            StudyCard(
                question: card.question,
                answer: card.answer,
                box: card.box,
                dueDate: card.dueInDays.flatMap { calendar.date(byAdding: .day, value: $0, to: today) },
                lastReviewedAt: card.box > 0 ? today : nil,
                source: spec.source(for: card),
                explanation: card.explanation,
                distractors: card.distractors
            )
        }
        let demoSet = StudySet(
            title: spec.title,
            document: StudyDocument(title: spec.title, lines: spec.lines, pageBreaks: spec.pageBreaks),
            cards: cards,
            sourceType: .demo,
            isDemo: true
        )

        savedSets = [demoSet] + savedSets
        saveSavedSets()
    }

    func saveSavedSets() {
        hasUnsavedChanges = false
        guard libraryIssue != .unreadable else { return }
        do {
            try libraryFile.save(savedSets, outputFormatting: [.prettyPrinted, .sortedKeys])
        } catch {
            logger.error("Failed to save sets: \(error.localizedDescription)")
        }
    }

    func loadSet(_ set: StudySet) {
        document = set.document
        flashcards = set.cards
        activeSetID = set.id
    }

    private func isDemoSet(_ set: StudySet) -> Bool {
        return set.isDemo || set.sourceType == .demo
    }

    func applyDemoMode() {
        if demoModeEnabled {
            seedDemoSetsIfNeeded()
            if let demoSet = savedSets.first(where: { isDemoSet($0) }) {
                document = demoSet.document
                flashcards = demoSet.cards
                activeSetID = demoSet.id
            }
        } else {
            let demoSets = savedSets.filter { isDemoSet($0) }
            let demoIDs = Set(demoSets.map(\.id))
            let demoTitles = Set(demoSets.map(\.document.title))
            if let activeSetID, demoIDs.contains(activeSetID) {
                self.activeSetID = nil
                self.document = nil
                self.flashcards = []
            } else if let document, demoTitles.contains(document.title) {
                self.document = nil
                self.flashcards = []
            }

            savedSets.removeAll { isDemoSet($0) }
            saveSavedSets()
        }
    }

    func deleteSet(_ set: StudySet) {
        savedSets.removeAll { $0.id == set.id }
        if activeSetID == set.id {
            activeSetID = nil
        }
        saveSavedSets()
        // Left on, the next launch would seed the sample the user just deleted.
        if isDemoSet(set) && demoModeEnabled {
            demoModeEnabled = false
        }
    }

    func deleteAllStudyData(drafts: DraftStore, sessions: SessionStore) {
        demoModeEnabled = false
        savedSets = []
        document = nil
        flashcards = []
        activeSetID = nil
        drafts.set(nil)
        sessions.removeAll()
        StreakStore.setFrozenDays([])
        saveSavedSets()
    }

    func addCards(_ cards: [StudyCard], toSetWithID setID: UUID) {
        guard let index = savedSets.firstIndex(where: { $0.id == setID }),
              !isDemoSet(savedSets[index]) else { return }
        var seen = Set(savedSets[index].cards.map(\.id))
        // A line range indexes the draft's document, which the existing set doesn't
        // store; kept, it would point at unrelated lines of the set's own document.
        let added = cards.compactMap { card -> StudyCard? in
            guard seen.insert(card.id).inserted else { return nil }
            var card = card
            card.source?.lineRange = nil
            return card
        }
        guard !added.isEmpty else { return }
        savedSets[index].cards.append(contentsOf: added)
        savedSets[index].updatedAt = Date()
        if activeSetID == setID {
            flashcards = savedSets[index].cards
        }
        saveSavedSets()
    }

    func renameSet(id: UUID, title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let index = savedSets.firstIndex(where: { $0.id == id }) else { return }
        savedSets[index].title = trimmed
        savedSets[index].updatedAt = Date()
        saveSavedSets()
    }
}
