//
//  DistractorRefiner.swift
//  QuickStudy
//

import Foundation

/// The model treats distractors as a fifth field and fails in predictable ways: it
/// paraphrases the correct answer, writes options far shorter than it, and invents
/// vocabulary that never appears in the source. Exact-match filtering caught none of these.
enum DistractorRefiner {
    private nonisolated static let paraphraseThreshold = 0.7
    private nonisolated static let restatementThreshold = 0.8
    private nonisolated static let sameNumberThreshold = 0.4
    /// The on-device model explains itself in its answers and keeps its wrong options short. Below
    /// this the length gives the answer away, but other cards' answers, the fallback, do so more.
    private nonisolated static let minLengthRatio = 0.3
    private nonisolated static let maxLengthRatio = 2.5
    private nonisolated static let absoluteSlack = 20
    nonisolated static let optionCount = 3

    /// The on-device model sometimes labels its own wrong answers as wrong.
    private nonisolated static let selfCorrections = [
        "incorrect", "misconception", "misrepresent", "mistaken", "misunderst", "not described", "not mentioned", "wrong answer",
        "malentendid", "erróne", "no se menciona", "no se describe",
        "idée fausse", "erroné", "à tort", "n'est pas mentionné", "n'est pas décrit",
        "inkorrekt", "fälschlich", "missverständnis", "nicht erwähnt", "nicht beschrieben",
        "incorret", "equívoc", "equivocad", "não mencionad", "não descrit",
        "誤解", "誤って", "間違", "混同", "正しくない",
        "오해", "잘못", "혼동", "틀린",
    ]

    /// Pass the whole document as `source` at generation time. At quiz time pass nil: a card
    /// only keeps its one-sentence excerpt, and a good confusable term from elsewhere in the
    /// notes shares no words with it. `excerpt` is the one sentence the card is based on; with
    /// it, a wrong answer that changes a single detail can be told apart from a paraphrase.
    nonisolated static func refine(_ candidates: [String], answer: String, source: String?, excerpt: String? = nil) -> [String] {
        accept(candidates, answer: answer, existing: [], needed: optionCount, sourceTokens: source.map(tokens), excerpt: excerpt)
    }

    /// Other cards' answers, used when the model produced fewer than three usable options.
    /// These legitimately share no vocabulary with this card's source, so the source check
    /// is skipped.
    /// Another card's answer is only a believable option when it is the same kind of thing:
    /// a percentage question offered "a severe fiscal crisis" gives itself away.
    nonisolated static func backfill(_ pool: [String], answer: String, existing: [String], needed: Int) -> [String] {
        accept(pool, answer: answer, existing: existing, needed: needed, sourceTokens: nil, matchesNumericKind: true)
    }

    /// Last resort. Every quality rule is dropped except exact duplication, because a
    /// two-option "multiple choice" question is worse than a weak distractor.
    nonisolated static func pad(_ pool: [String], answer: String, existing: [String], needed: Int) -> [String] {
        accept(pool, answer: answer, existing: existing, needed: needed, sourceTokens: nil, enforceQuality: false)
    }

    nonisolated private static func accept(
        _ candidates: [String],
        answer: String,
        existing: [String],
        needed: Int,
        sourceTokens: Set<String>?,
        excerpt: String? = nil,
        enforceQuality: Bool = true,
        matchesNumericKind: Bool = false
    ) -> [String] {
        guard needed > 0 else { return [] }

        let answerTokens = tokens(answer)
        let excerptTokens = excerpt.map(tokens) ?? []
        let band = lengthBand(for: answer)

        var kept: [String] = []
        var seen = existing

        for candidate in candidates {
            let text = closingSentence(candidate.trimmingCharacters(in: .whitespacesAndNewlines), like: answer)
            guard !text.isEmpty else { continue }
            guard text.caseInsensitiveCompare(answer) != .orderedSame else { continue }
            guard !seen.contains(where: { $0.caseInsensitiveCompare(text) == .orderedSame }) else { continue }

            if enforceQuality {
                guard text.count >= band.lower, text.count <= band.upper else { continue }
                // A full sentence among short phrases, or the reverse, marks itself as wrong.
                guard isSentence(text) == isSentence(answer) else { continue }
                if admitsBeingWrong(text, answer: answer) { continue }
                if matchesNumericKind, containsDigit(text) != containsDigit(answer) { continue }

                // The token rules do not apply when there are no tokens to compare, which
                // is the case for any answer whose words are all under three characters.
                let candidateTokens = tokens(text)
                let changesOneDetail = changesDetail(
                    text, of: answer, excerptTokens: excerptTokens, sourceTokens: sourceTokens
                )
                if !candidateTokens.isEmpty, !changesOneDetail {
                    if restates(candidateTokens, answerTokens) { continue }
                    if !excerptTokens.isEmpty, candidateTokens.isSubset(of: excerptTokens),
                       similarity(candidateTokens, excerptTokens) >= paraphraseThreshold { continue }
                    if !answerTokens.isEmpty,
                       similarity(candidateTokens, answerTokens) >= paraphraseThreshold { continue }
                    // "about 97 percent" restates "roughly 97 percent" even though half the words differ.
                    // A sentence that keeps the year and changes what happened is a fair wrong answer.
                    let answerNumbers = answerTokens.filter { $0.contains(where: \.isNumber) }
                    if !answerNumbers.isEmpty,
                       candidateTokens.filter({ $0.contains(where: \.isNumber) }) == answerNumbers,
                       similarity(candidateTokens, answerTokens) >= sameNumberThreshold { continue }
                    if let sourceTokens, candidateTokens.isDisjoint(with: sourceTokens) { continue }
                    if seen.contains(where: { similarity(tokens($0), candidateTokens) >= paraphraseThreshold }) { continue }
                }
            }

            kept.append(text)
            seen.append(text)
            if kept.count == needed { break }
        }
        return kept
    }

    nonisolated private static func admitsBeingWrong(_ candidate: String, answer: String) -> Bool {
        let candidate = candidate.lowercased().replacing("\u{2019}", with: "'")
        let answer = answer.lowercased().replacing("\u{2019}", with: "'")
        return selfCorrections.contains { candidate.contains($0) && !answer.contains($0) }
    }

    /// Part of the answer, or the answer inside a longer sentence. Word overlap alone misses
    /// both: "the lithosphere includes transform boundaries, where plates slide past each other"
    /// is mostly other words, and still answers how plates move there.
    nonisolated private static func restates(_ candidate: Set<String>, _ answer: Set<String>) -> Bool {
        let shared = candidate.intersection(answer).count
        if candidate.count >= 3, shared == candidate.count { return true }
        guard answer.count >= 3 else { return false }
        if shared == answer.count { return true }
        let extra = (candidate.count - shared) - (answer.count - shared)
        return Double(shared) >= Double(answer.count) * restatementThreshold && extra >= 3
    }

    /// "About 3 percent of Earth's water" shares nearly every word with the right answer, which
    /// is what makes it a good wrong one. The word that changed has to come from the card's own
    /// sentence, and its replacement must not: the same sentence often holds a synonym the
    /// answer was reworded from, and swapping that in would leave a second correct option.
    nonisolated private static func changesDetail(
        _ candidate: String,
        of answer: String,
        excerptTokens: Set<String>,
        sourceTokens: Set<String>?
    ) -> Bool {
        guard !excerptTokens.isEmpty else { return false }
        let answerTokens = tokens(answer)
        let candidateTokens = tokens(candidate)
        var removed = answerTokens.subtracting(candidateTokens)
        var added = candidateTokens.subtracting(answerTokens)

        // "contain" and "contains" follow from the changed word; they are not changes themselves.
        for word in removed {
            guard !word.contains(where: \.isNumber),
                  let inflected = added.first(where: { $0.hasPrefix(word) || word.hasPrefix($0) }) else { continue }
            removed.remove(word)
            added.remove(inflected)
        }

        guard (1...2).contains(removed.count), (1...2).contains(added.count) else { return false }
        return removed.isSubset(of: excerptTokens)
            && added.isDisjoint(with: excerptTokens)
            && added.allSatisfy { word in
                word.contains(where: \.isNumber) || sourceTokens?.contains(word) ?? true
            }
    }

    /// Proportional bounds alone collapse for short answers: "ATP" accepts only two to
    /// seven characters, rejecting every real option. The absolute slack keeps the band
    /// usable at that scale and leaves it unchanged for long prose answers.
    nonisolated private static func lengthBand(for answer: String) -> (lower: Int, upper: Int) {
        let length = answer.count
        let lower = min(Double(length) * minLengthRatio, Double(length - absoluteSlack))
        let upper = max(Double(length) * maxLengthRatio, Double(length + absoluteSlack))
        return (max(1, Int(lower)), Int(upper))
    }

    /// Words of three or more characters stand in for a stopword list. A real one would
    /// need to be per-language, and the threshold comparisons are tolerant enough without it.
    /// Numbers are kept at any length: dropping "97" made "roughly 3 percent" read as a
    /// paraphrase of "roughly 97 percent", so every changed-number distractor was discarded.
    /// Chinese, Japanese and Korean do not separate words the way these rules assume
    /// (no spaces, or particles fused to the word), so their text is compared by character
    /// pairs instead. Whole-word tokens there never overlap, which rejected every distractor
    /// as "not from the source".
    nonisolated private static func tokens(_ text: String) -> Set<String> {
        var result: Set<String> = []
        for word in text.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted) where !word.isEmpty {
            var run: [Character] = []
            var runIsUnspaced = false
            func flush() {
                if runIsUnspaced {
                    // A lone character is a whole word here (水, 물), so it still counts.
                    if run.count == 1 { result.insert(String(run)) }
                    for index in run.indices.dropLast() { result.insert(String(run[index...index + 1])) }
                } else if run.count > 2 || run.contains(where: \.isNumber) {
                    result.insert(String(run))
                }
                run.removeAll(keepingCapacity: true)
            }
            for character in word {
                let unspaced = isUnspacedScript(character)
                if unspaced != runIsUnspaced { flush() }
                runIsUnspaced = unspaced
                run.append(character)
            }
            flush()
        }
        return result
    }

    nonisolated private static func isUnspacedScript(_ character: Character) -> Bool {
        guard let scalar = character.unicodeScalars.first else { return false }
        switch scalar.value {
        case 0x3040...0x30FF, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xAC00...0xD7AF, 0xF900...0xFAFF:
            return true
        default:
            return false
        }
    }

    nonisolated private static func isSentence(_ text: String) -> Bool {
        guard let last = text.last else { return false }
        return ".!?。！？".contains(last) && text.split(separator: " ").count > 3
    }

    /// The on-device model writes its answers as sentences and drops the final period from the
    /// wrong ones, which would otherwise read as fragments and all be rejected.
    nonisolated private static func closingSentence(_ text: String, like answer: String) -> String {
        guard isSentence(answer), !isSentence(text), let last = text.last, last.isLetter || last.isNumber,
              text.first?.isUppercase == true, text.split(separator: " ").count > 3 else { return text }
        return text + "."
    }

    nonisolated private static func containsDigit(_ text: String) -> Bool {
        text.contains(where: \.isNumber)
    }

    nonisolated private static func similarity(_ a: Set<String>, _ b: Set<String>) -> Double {
        let union = a.union(b)
        guard !union.isEmpty else { return 0 }
        return Double(a.intersection(b).count) / Double(union.count)
    }
}
