import BrailleTranslation
import XCTest

final class BrailleTranslationTests: XCTestCase {
    func testRussianLiteraryPagePreservesItsLineLayout() async throws {
        let raw = "\n⠼⠋\n\n⠎⠊⠝⠊⠯ ⠞⠗⠁⠍⠺⠁⠯⠂\n⠘⠏⠑⠞⠗  ⠼⠁⠃⠉\n"
        let text = try await BrailleTranslator.shared.translate(raw, using: .russian)
        XCTAssertEqual(text, "\n6\n\nсиний трамвай,\nПетр  123\n")
    }

    func testEnglishContractionsDependOnTheSelectedTable() async throws {
        let raw = "⠃"
        let grade1 = try await BrailleTranslator.shared.translate(raw, using: .englishUncontracted)
        let grade2 = try await BrailleTranslator.shared.translate(raw, using: .englishContracted)
        XCTAssertEqual(grade1, "b")
        XCTAssertEqual(grade2, "but")

        let sentence = try await BrailleTranslator.shared.translate(
            "⠹ ⠊⠎ ⠍⠽ ⠋⠌ ⠁⠞⠞⠑⠍⠏⠞", using: .englishContracted)
        XCTAssertEqual(sentence, "this is my first attempt")
    }

    func testGermanCapitalsNumbersAndPunctuation() async throws {
        let text = try await BrailleTranslator.shared.translate(
            "⠨⠁⠝⠝⠁ ⠓⠁⠞ ⠼⠁⠃ ⠨⠃⠳⠉⠓⠑⠗⠄", using: .german)
        XCTAssertEqual(text, "Anna hat 12 Bücher.")
    }

    func testGermanGradeOneReadingRules() async throws {
        // All eight Grade 1 contractions, then the context-dependent section sign.
        let words = try await BrailleTranslator.shared.translate(
            "⠓⠡⠎ ⠓⠣⠞⠑ ⠍⠩⠝ ⠊⠹ ⠱⠥⠇⠑ ⠾⠩⠝ ⠓⠌⠎⠑⠗ ⠇⠬⠃⠑", using: .germanPartiallyContracted)
        XCTAssertEqual(words, "haus heute mein ich schule stein häuser liebe")
        let section = try await BrailleTranslator.shared.translate("⠬ ⠼⠁⠃", using: .germanPartiallyContracted)
        XCTAssertEqual(section, "§  12")
    }

    func testPinnedEuropeanCodesOnSignsAndPackaging() async throws {
        // Fixed six-dot transcripts from forward translation with the pinned tables.
        let cases: [(BrailleTable, String, String)] = [
            (.germanPartiallyContracted,
             "⠨⠱⠥⠇⠑ ⠊⠹ ⠍⠩⠝ ⠨⠋⠗⠣⠝⠙ ⠞⠗⠜⠛⠞ ⠱⠪⠝⠑ ⠛⠗⠳⠝⠑ ⠨⠾⠗⠳⠍⠏⠋⠑ ⠙⠗⠡⠮⠑⠝",
             "Schule ich mein Freund trägt schöne grüne Strümpfe draußen"),
            (.frenchUncontracted, "⠿⠞⠿⠂ ⠋⠗⠮⠗⠑⠂ ⠋⠣⠞⠑⠂ ⠯⠁⠂ ⠉⠪⠥⠗", "été, frère, fête, ça, cœur"),
            (.frenchUncontracted, "⠨⠨⠙⠑⠗⠕⠭⠁⠞ ⠠⠣⠼ ⠍⠛", "DEROXAT 20 mg"),
            (.frenchContracted, "⠃⠚ ⠡ ⠇ ⠍⠬⠙⠑", "bonjour tout le monde"),
            (.spanish, "⠨⠨⠙⠑⠗⠕⠭⠁⠞ ⠼⠃⠚ ⠍⠛", "DEROXAT 20 mg"),
            // ¡/! and ¿/? share cells. This is the canonical es-g1 back-translation.
            (.spanish, "⠖⠨⠟⠥⠮ ⠏⠊⠝⠛⠳⠊⠝⠕⠖ ⠢⠨⠑⠎⠞⠷ ⠁⠟⠥⠌ ⠑⠇ ⠝⠊⠻⠕⠢ ⠷ ⠮ ⠌ ⠬ ⠾ ⠻ ⠳",
             "!Qué pingüino! ?Está aquí el niño? á é í ó ú ñ ü")
        ]
        for (table, raw, expected) in cases {
            let text = try await BrailleTranslator.shared.translate(raw, using: table)
            XCTAssertEqual(text, expected, table.label)
        }
    }

    func testSixLanguageGroupsCoverEveryTableAndKeepStoredGermanCode() {
        let grouped = BrailleLanguage.allCases.flatMap(\.tables)
        XCTAssertEqual(BrailleLanguage.allCases.count, 6)
        XCTAssertEqual(grouped.count, 12)
        XCTAssertEqual(Set(grouped), Set(BrailleTable.allCases))
        XCTAssertEqual(BrailleTable(rawValue: "german"), .german)
    }

    func testSuggestionRecognizesClearFrenchAndPreservesCurrentCode() async {
        let sign = "⠕⠾ ⠑⠎⠞ ⠇⠁ ⠎⠕⠗⠞⠊⠑ ⠙⠑ ⠎⠑⠉⠕⠥⠗⠎ ⠷ ⠛⠁⠥⠉⠓⠑"
        let suggestion = await BrailleTableSuggestion.suggest(for: sign, current: .russian)
        XCTAssertEqual(suggestion, .frenchUncontracted)
        let alreadySelected = await BrailleTableSuggestion.suggest(for: sign, current: .frenchUncontracted)
        XCTAssertNil(alreadySelected)
    }

    func testSuggestionsUseDistinctiveContractionsAndAccents() async {
        let cases: [(String, BrailleTable)] = [
            ("⠃⠚ ⠡ ⠇ ⠍⠬⠙⠑", .frenchContracted),
            ("⠊⠝⠋⠕⠗⠍⠁⠉⠊⠬⠝ ⠑⠝ ⠑⠎⠏⠁⠻⠕⠇", .spanish),
        ]
        for (raw, expected) in cases {
            let suggestion = await BrailleTableSuggestion.suggest(for: raw, current: .englishUncontracted)
            XCTAssertEqual(suggestion, expected)
        }
    }

    func testSuggestionAbstainsForShortSignsAndNumbers() async {
        for raw in ["", "⠼⠁", "⠎⠕⠗⠞⠊⠑", "⠼⠁⠃⠉⠙⠑⠋⠛⠓⠊⠚", String(repeating: "⠁", count: 16)] {
            let suggestion = await BrailleTableSuggestion.suggest(for: raw, current: .englishUncontracted)
            XCTAssertNil(suggestion, raw)
        }
    }

    func testBlankCellsAndSpacesPreserveIndentationAndRepeatedSpaces() async throws {
        let text = try await BrailleTranslator.shared.translate(
            "⠀ ⠁⠀ ⠃ \n⠀⠉⠀\n", using: .englishUncontracted)
        XCTAssertEqual(text, "  a  b \n c \n")
    }

    func testUndecodableCellsAndIsolatedIndicatorRemainVisible() async throws {
        let text = try await BrailleTranslator.shared.translate("⣿ ⠁\n⠠\n⠃ ⣿", using: .englishUncontracted)
        XCTAssertEqual(text, "⣿ a\n⠠\nb ⣿")
    }

    func testChinesePinyinWithOriginalShortFixtures() async throws {
        let common = try await BrailleTranslator.shared.translate(
            "⠝⠓⠖⠄\n⠼⠚⠑", using: .chinesePinyin)
        XCTAssertEqual(common, "nǐhǎo\n05")
        let twoCell = try await BrailleTranslator.shared.translate(
            "⠋ ⠼⠚⠑", using: .chineseTwoCellPinyin)
        XCTAssertEqual(twoCell, "shì 05")
    }

    func testMissingHanziLexiconUsesPinyinAndKeepsLineBreaks() async throws {
        try XCTSkipIf(BrailleTranslator.hasHanziLexicon,
                      "This check covers the source candidate without optional dictionary data.")
        for (simplified, pinyin) in [(BrailleTable.chineseSimplified, BrailleTable.chinesePinyin),
                                     (.chineseTwoCellSimplified, .chineseTwoCellPinyin)] {
            let input = "⠋\n  ⠼⠚⠑"
            let fallback = try await BrailleTranslator.shared.translate(input, using: simplified)
            let expected = try await BrailleTranslator.shared.translate(input, using: pinyin)
            XCTAssertEqual(fallback, expected)
            XCTAssertEqual(fallback.components(separatedBy: "\n").count, 2)
        }
    }

    func testEveryIsolatedSixDotCellHasVisibleOutput() async throws {
        let raw = (0x2801...0x283F).map { String(Unicode.Scalar($0)!) }.joined(separator: "\n")
        for table in BrailleTable.allCases {
            let text = try await BrailleTranslator.shared.translate(raw, using: table)
            let lines = text.components(separatedBy: "\n")
            XCTAssertEqual(lines.count, 63, table.label)
            for line in lines {
                XCTAssertFalse(line.trimmingCharacters(in: .whitespaces).isEmpty, table.label)
                XCTAssertFalse(line.unicodeScalars.contains {
                    CharacterSet.controlCharacters.contains($0) || $0.properties.generalCategory == .privateUse
                }, table.label)
            }
        }
    }
}
