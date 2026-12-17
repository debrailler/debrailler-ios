import Foundation
import NaturalLanguage
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Offers a result-local alternative only when the supported codes provide clear evidence.
public enum BrailleTableSuggestion {
    public static func suggest(for transcript: String, current: BrailleTable) async -> BrailleTable? {
        // Keep work independent of page length. Whitespace at the start of a page is common.
        let scalars = transcript.unicodeScalars.drop(while: { $0.properties.isWhitespace || $0.value == 0x2800 })
        let sample = String(scalars.prefix(80))
        let cells = sample.unicodeScalars.filter { (0x2801...0x283F).contains($0.value) }
        guard cells.count >= 8, Set(cells).count >= 3 else { return nil }

        let texts = await BrailleTranslator.shared.suggestionReadings(sample, preferring: current)
        // Each distinct rendering needs one language analysis, even when several
        // codes produce it. The model instances are independent and thread-confined.
        var candidates = await withTaskGroup(of: [Reading].self, returning: [Reading].self) { group in
            for (text, tables) in texts {
                group.addTask {
                    guard !Task.isCancelled else { return [] }
                    let recognizer = NLLanguageRecognizer()
                    recognizer.processString(text)
                    let likelihoods = recognizer.languageHypotheses(withMaximum: 5)
                    let raw = text.unicodeScalars.filter { (0x2801...0x28FF).contains($0.value) }.count
                    let coverage = 1 - Double(raw) / Double(text.unicodeScalars.count)
                    return tables.compactMap { table in
                        let language = NLLanguage(rawValue: table.language.rawValue)
                        let confidence = (likelihoods[language] ?? 0) * coverage
                        return confidence >= 0.55 ? Reading(table: table, text: text, confidence: confidence) : nil
                    }
                }
            }
            var result: [Reading] = []
            for await readings in group { result.append(contentsOf: readings) }
            return result
        }
        for (scheme, simplified, pinyin) in [
            (ChineseBrailleScheme.current, BrailleTable.chineseSimplified, BrailleTable.chinesePinyin),
            (.twoCell, .chineseTwoCellSimplified, .chineseTwoCellPinyin)
        ] {
            let confidence = ChineseBrailleDecoder.suggestionConfidence(sample, scheme: scheme)
            if confidence >= 0.55 {
                let showPinyin = !BrailleTranslator.hasHanziLexicon
                    || current == .chinesePinyin || current == .chineseTwoCellPinyin
                candidates.append(Reading(table: showPinyin ? pinyin : simplified, text: "", confidence: confidence))
            }
        }

        guard !Task.isCancelled, candidates.contains(where: { $0.table != current && $0.confidence >= 0.80 }) else {
            return nil
        }
        candidates.sort { $0.confidence > $1.confidence }
        // Unambiguous language identification needs no spell service on the UI actor.
        // Confirm close calls against the system dictionaries before offering a switch.
        if let best = candidates.first, best.confidence >= 0.92,
           best.confidence - (candidates.dropFirst().first?.confidence ?? 0) >= 0.30 {
            return best.table == current ? nil : best.table
        }
        return await bestReading(candidates, current: current)
    }

    private struct Reading: Sendable {
        let table: BrailleTable
        let text: String
        var confidence: Double
    }

    @MainActor private static func bestReading(_ readings: [Reading], current: BrailleTable) -> BrailleTable? {
        guard !Task.isCancelled else { return nil }
        var ranked = readings
        for index in ranked.indices where ranked[index].table.language != .chinese {
            let reading = ranked[index]
            // A guessed language alone can reward gibberish in its native script. Check
            // the first few complete words against an installed dictionary as well.
            let words = reading.text.split(whereSeparator: { !$0.isLetter }).filter { $0.count >= 2 }.prefix(4)
            if let fraction = dictionaryCoverage(words.map { String($0) }, language: reading.table.language.rawValue) {
                ranked[index].confidence *= 0.55 + 0.45 * fraction
            }
        }
        ranked.sort { $0.confidence > $1.confidence }
        guard let best = ranked.first, best.table != current, best.confidence >= 0.80,
              best.confidence - (ranked.dropFirst().first?.confidence ?? 0) >= 0.15 else { return nil }
        return best.table
    }

    #if canImport(UIKit)
    @MainActor private static let checker = UITextChecker()
    #endif

    @MainActor private static let dictionaries: [String: String] = {
        #if canImport(UIKit)
        let available = UITextChecker.availableLanguages
        #else
        let available = NSSpellChecker.shared.availableLanguages
        #endif
        var result: [String: String] = [:]
        for identifier in available {
            if let language = Locale(identifier: identifier).language.languageCode?.identifier, result[language] == nil {
                result[language] = identifier
            }
        }
        return result
    }()

    @MainActor private static func dictionaryCoverage(_ words: [String], language: String) -> Double? {
        guard !words.isEmpty, let available = dictionaries[language] else { return nil }
        let phrase = words.joined(separator: " ")
        if firstMisspelling(in: phrase, language: available) == NSNotFound { return 1 }
        let known = words.filter { firstMisspelling(in: $0, language: available) == NSNotFound }.count
        return Double(known) / Double(words.count)
    }

    @MainActor private static func firstMisspelling(in text: String, language: String) -> Int {
        #if canImport(UIKit)
        checker.rangeOfMisspelledWord(in: text, range: NSRange(text.startIndex..., in: text),
                                      startingAt: 0, wrap: false, language: language).location
        #else
        NSSpellChecker.shared.checkSpelling(of: text, startingAt: 0, language: language,
                                            wrap: false, inSpellDocumentWithTag: 0, wordCount: nil).location
        #endif
    }
}

private extension BrailleTranslator {
    func suggestionReadings(_ sample: String, preferring current: BrailleTable) -> [String: [BrailleTable]] {
        var readings: [String: [BrailleTable]] = [:]
        let tables = [current] + BrailleTable.allCases.filter { $0 != current }
        for table in tables where table.language != .chinese {
            guard !Task.isCancelled else { return [:] }
            guard let text = try? translate(sample, using: table).lowercased(),
                  text.lazy.filter(\.isLetter).prefix(8).count == 8 else { continue }
            // Identical output across grades of the same language cannot identify the
            // grade. Preserve a matching selection or use its uncontracted variant.
            if readings[text]?.contains(where: { $0.language == table.language }) != true {
                readings[text, default: []].append(table)
            }
        }
        return readings
    }
}
