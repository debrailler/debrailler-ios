import Foundation

enum ChineseBrailleScheme: Sendable {
    /// Mainland Current Braille (现行盲文) and Common Braille Scheme (国家通用盲文).
    case current
    /// Mainland Two-cell Braille (双拼盲文, GB/T 15720-2008).
    case twoCell
}

enum ChineseBrailleOutput: Sendable {
    case pinyin
    case simplified
}

/// Deterministic Mainland Chinese Braille decoder (Current/Common and Two-cell)
/// with Pinyin rendering and offline frequency-ranked Simplified Chinese conversion.
struct ChineseBrailleDecoder {
    struct Syllable {
        let pinyin: String
        let tone: Int?
        /// Explicit Hanzi override for unambiguous shorthand cells (e.g. CBS 的/么/你/他/她/它).
        let fixedHanzi: String?

        init(_ pinyin: String, tone: Int? = nil, fixedHanzi: String? = nil) {
            self.pinyin = pinyin
            self.tone = tone
            self.fixedHanzi = fixedHanzi
        }
    }

    private enum Token {
        case syllables([Syllable])
        case space(Int)
        case number(String)
        case latin(String)
        case punctuation(hanzi: String, pinyin: String, consumesFollowingSpaceInHanzi: Bool)
        case raw(String)
    }

    private struct LexiconEntry {
        let word: String
        let tones: [UInt8]
        let logFreqTenths: Int16
    }

    // MARK: - Lexicon

    private static let logTotalFreq: Double = 17.91
    private static let toneMismatchPenalty: Double = 4.5

    private static let lexicon: [String: [LexiconEntry]] = loadLexicon()
    static var hasHanziLexicon: Bool { !lexicon.isEmpty }

    private static func loadLexicon() -> [String: [LexiconEntry]] {
        guard let url = Bundle.module.url(
            forResource: "zh-cn-lexicon",
            withExtension: "deflate",
            subdirectory: "Chinese"
        ),
              let compressed = try? Data(contentsOf: url),
              let raw = try? (compressed as NSData).decompressed(using: .zlib) as Data,
              let text = String(data: raw, encoding: .utf8)
        else {
            return [:]
        }

        var map: [String: [LexiconEntry]] = [:]
        map.reserveCapacity(75_000)

        for line in text.split(separator: "\n", omittingEmptySubsequences: true) {
            guard let tab = line.firstIndex(of: "\t") else { continue }
            let key = String(line[..<tab])
            let rest = line[line.index(after: tab)...]
            var entries: [LexiconEntry] = []
            for item in rest.split(separator: ",") {
                guard let c1 = item.firstIndex(of: ":") else { continue }
                let afterC1 = item.index(after: c1)
                guard let c2 = item[afterC1...].firstIndex(of: ":") else { continue }
                let word = String(item[..<c1])
                let tonesSlice = item[afterC1..<c2]
                let scoreSlice = item[item.index(after: c2)...]
                guard let score = Int16(scoreSlice) else { continue }
                var tones: [UInt8] = []
                tones.reserveCapacity(tonesSlice.count)
                for byte in tonesSlice.utf8 {
                    tones.append(byte >= 48 && byte <= 57 ? byte - 48 : 0)
                }
                entries.append(LexiconEntry(word: word, tones: tones, logFreqTenths: score))
            }
            if !entries.isEmpty {
                map[key] = entries
            }
        }
        return map
    }

    /// Count marked syllables using the same grammar as the reader. A sequence of Han
    /// characters alone is weak evidence: the frequency decoder can render ambiguous
    /// Latin Braille as Chinese too. This check also avoids loading the Hanzi lexicon.
    static func suggestionConfidence(_ sample: String, scheme: ChineseBrailleScheme) -> Double {
        var syllables = 0
        var marked = 0
        var words = Set<[String]>()
        for line in sample.split(whereSeparator: \.isNewline) {
            let cells = line.unicodeScalars.map { $0.value == 0x20 ? 0x2800 : $0.value }
            let tokens = scheme == .current ? tokenizeCurrent(cells) : tokenizeTwoCell(cells)
            for token in tokens {
                switch token {
                case .syllables(let group):
                    words.insert(group.map(\.pinyin))
                    syllables += group.count
                    marked += group.filter { $0.tone != nil || $0.fixedHanzi != nil }.count
                case .raw: return 0
                case .space, .number, .latin, .punctuation: continue
                }
            }
        }
        guard words.count >= 2, syllables >= 8, marked >= 4 else { return 0 }
        return Double(marked) / Double(syllables)
    }

    // MARK: - Entry Point

    static func translate(
        _ transcript: String,
        scheme: ChineseBrailleScheme,
        output: ChineseBrailleOutput
    ) throws -> String {
        var result = ""
        var cells: [UInt32] = []

        for scalar in transcript.unicodeScalars {
            switch scalar.value {
            case 0x20:
                cells.append(0x2800)
            case 0x2800...0x28FF:
                cells.append(scalar.value)
            default:
                try Task.checkCancellation()
                result += translateLine(cells, scheme: scheme, output: output)
                cells.removeAll(keepingCapacity: true)
                result.unicodeScalars.append(scalar)
            }
        }
        try Task.checkCancellation()
        result += translateLine(cells, scheme: scheme, output: output)
        return result
    }

    private static func translateLine(
        _ cells: [UInt32],
        scheme: ChineseBrailleScheme,
        output: ChineseBrailleOutput
    ) -> String {
        guard !cells.isEmpty else { return "" }
        let tokens: [Token] = switch scheme {
        case .current: tokenizeCurrent(cells)
        case .twoCell: tokenizeTwoCell(cells)
        }
        let formatted: String = switch output {
        case .pinyin: renderPinyin(tokens)
        case .simplified: hasHanziLexicon ? renderSimplified(tokens) : renderPinyin(tokens)
        }
        if formatted.allSatisfy(\.isWhitespace), cells.contains(where: { $0 != 0x2800 }) {
            return String(decoding: cells, as: UTF32.self).replacingOccurrences(of: "⠀", with: " ")
        }
        return formatted
    }

    // MARK: - Current / Common Chinese Braille (现行盲文 / 国家通用盲文)

    private static let currentInitials: [UInt32: String] = [
        0x2803: "b",  0x280F: "p",  0x280D: "m",  0x280B: "f",
        0x2819: "d",  0x281E: "t",  0x281D: "n",  0x2807: "l",
        0x281B: "g",  0x2805: "k",  0x2813: "h",
        0x280C: "zh", 0x281F: "ch", 0x2831: "sh", 0x281A: "r",
        0x2835: "z",  0x2809: "c",  0x280E: "s",
    ]

    private static let standaloneInitialSyllables: Set<String> = [
        "zh", "ch", "sh", "r", "z", "c", "s",
    ]

    private static let currentFinals: [UInt32: String] = [
        0x2814: "a",    0x2822: "e",    0x280A: "i",    0x2825: "u",    0x282C: "ü",
        0x282A: "ai",   0x2816: "ao",   0x282E: "ei",   0x2837: "ou",
        0x282B: "ia",   0x281C: "iao",  0x2811: "ie",   0x2833: "iu",
        0x283F: "ua",   0x283D: "uai",  0x283A: "ui",   0x2815: "uo",   0x283E: "üe",  0x2817: "er",
        0x2827: "an",   0x2826: "ang",  0x2834: "en",   0x283C: "eng",
        0x2829: "ian",  0x282D: "iang", 0x2823: "in",   0x2821: "ing",
        0x2839: "iong", 0x2832: "ong",  0x283B: "uan",  0x2836: "uang",
        0x2812: "un",   0x282F: "üan",  0x2838: "ün",
    ]

    private static let currentTones: [UInt32: Int] = [
        0x2801: 1, 0x2802: 2, 0x2804: 3, 0x2806: 4,
    ]

    private static let zeroInitialMap: [String: String] = [
        "i": "yi", "ia": "ya", "iao": "yao", "ie": "ye", "iu": "you",
        "ian": "yan", "iang": "yang", "in": "yin", "ing": "ying", "iong": "yong",
        "u": "wu", "ua": "wa", "uai": "wai", "ui": "wei", "uo": "wo",
        "uan": "wan", "uang": "wang", "un": "wen", "ong": "weng",
        "ü": "yu", "üe": "yue", "üan": "yuan", "ün": "yun",
    ]

    private static let brailleDigits: [UInt32: Character] = [
        0x2801: "1", 0x2803: "2", 0x2809: "3", 0x2819: "4", 0x2811: "5",
        0x280B: "6", 0x281B: "7", 0x2813: "8", 0x280A: "9", 0x281A: "0",
    ]

    private static let brailleLatin: [UInt32: Character] = [
        0x2801: "a", 0x2803: "b", 0x2809: "c", 0x2819: "d", 0x2811: "e",
        0x280B: "f", 0x281B: "g", 0x2813: "h", 0x280A: "i", 0x281A: "j",
        0x2805: "k", 0x2807: "l", 0x280D: "m", 0x281D: "n", 0x2815: "o",
        0x280F: "p", 0x281F: "q", 0x2817: "r", 0x280E: "s", 0x281E: "t",
        0x2825: "u", 0x2827: "v", 0x283A: "w", 0x282D: "x", 0x283D: "y",
        0x2835: "z",
    ]

    private static func combineInitialAndFinal(_ initial: String, _ final: String) -> String {
        if initial.isEmpty {
            return zeroInitialMap[final] ?? final
        }
        var ini = initial
        var fin = final
        if (ini == "g" || ini == "k" || ini == "h") && (fin.hasPrefix("i") || fin.hasPrefix("ü")) {
            ini = ini == "g" ? "j" : (ini == "k" ? "q" : "x")
        }
        if (ini == "j" || ini == "q" || ini == "x") && fin.hasPrefix("ü") {
            fin = "u" + fin.dropFirst()
        }
        if (ini == "b" || ini == "p" || ini == "m" || ini == "f") && fin == "e" {
            fin = "o"
        }
        return ini + fin
    }

    private static func tokenizeCurrent(_ cells: [UInt32]) -> [Token] {
        var tokens: [Token] = []
        var currentSyllables: [Syllable] = []
        var i = 0
        let n = cells.count
        var openDoubleQuote = true
        var openSingleQuote = true

        func flushSyllables() {
            if !currentSyllables.isEmpty {
                tokens.append(.syllables(currentSyllables))
                currentSyllables.removeAll(keepingCapacity: true)
            }
        }

        while i < n {
            let cell = cells[i]

            if cell == 0x2800 {
                flushSyllables()
                var j = i + 1
                while j < n && cells[j] == 0x2800 { j += 1 }
                tokens.append(.space(j - i))
                i = j
                continue
            }

            // Numbers: ⠼ + digits (optional decimal ⠲ or ⠄ between digits)
            if cell == 0x283C, i + 1 < n, brailleDigits[cells[i + 1]] != nil {
                flushSyllables()
                i += 1
                var number = ""
                while i < n {
                    if let digit = brailleDigits[cells[i]] {
                        number.append(digit)
                        i += 1
                    } else if (cells[i] == 0x2832 || cells[i] == 0x2804),
                              i + 1 < n, brailleDigits[cells[i + 1]] != nil {
                        number.append(".")
                        i += 1
                    } else {
                        break
                    }
                }
                tokens.append(.number(number))
                continue
            }

            // Multi-cell punctuation (longest first)
            if i + 2 < n, cells[i] == 0x2810, cells[i + 1] == 0x2810, cells[i + 2] == 0x2810 {
                flushSyllables()
                tokens.append(.punctuation(hanzi: "……", pinyin: "...", consumesFollowingSpaceInHanzi: true))
                i += 3
                continue
            }
            if i + 1 < n {
                let pair = (cells[i], cells[i + 1])
                switch pair {
                case (0x2820, 0x2824): // ⠠⠤
                    flushSyllables()
                    tokens.append(.punctuation(hanzi: "——", pinyin: "——", consumesFollowingSpaceInHanzi: false))
                    i += 2; continue
                case (0x2830, 0x2804): // ⠰⠄
                    flushSyllables()
                    tokens.append(.punctuation(hanzi: "（", pinyin: "(", consumesFollowingSpaceInHanzi: false))
                    i += 2; continue
                case (0x2820, 0x2806): // ⠠⠆
                    flushSyllables()
                    tokens.append(.punctuation(hanzi: "）", pinyin: ")", consumesFollowingSpaceInHanzi: true))
                    i += 2; continue
                case (0x2830, 0x2806): // ⠰⠆
                    flushSyllables()
                    tokens.append(.punctuation(hanzi: "【", pinyin: "[", consumesFollowingSpaceInHanzi: false))
                    i += 2; continue
                case (0x2810, 0x2824): // ⠐⠤
                    flushSyllables()
                    tokens.append(.punctuation(hanzi: "《", pinyin: "《", consumesFollowingSpaceInHanzi: false))
                    i += 2; continue
                case (0x2824, 0x2802): // ⠤⠂
                    flushSyllables()
                    tokens.append(.punctuation(hanzi: "》", pinyin: "》", consumesFollowingSpaceInHanzi: true))
                    i += 2; continue
                case (0x2810, 0x2806): // ⠐⠆
                    flushSyllables()
                    tokens.append(.punctuation(hanzi: "。", pinyin: ".", consumesFollowingSpaceInHanzi: true))
                    i += 2; continue
                case (0x2810, 0x2804): // ⠐⠄
                    flushSyllables()
                    tokens.append(.punctuation(hanzi: "？", pinyin: "?", consumesFollowingSpaceInHanzi: true))
                    i += 2; continue
                case (0x2830, 0x2802): // ⠰⠂
                    flushSyllables()
                    tokens.append(.punctuation(hanzi: "！", pinyin: "!", consumesFollowingSpaceInHanzi: true))
                    i += 2; continue
                case (0x2818, 0x2818): // ⠘⠘
                    flushSyllables()
                    let mark = openSingleQuote ? "‘" : "’"
                    let pyMark = "'"
                    let consume = !openSingleQuote
                    openSingleQuote.toggle()
                    tokens.append(.punctuation(hanzi: mark, pinyin: pyMark, consumesFollowingSpaceInHanzi: consume))
                    i += 2; continue
                default:
                    break
                }
            }

            // CBS / Current shorthand for 它: ⠈⠞ or ⠈⠞⠔ or ⠈⠞⠔⠁
            if cell == 0x2808, i + 1 < n, cells[i + 1] == 0x281E {
                i += 2
                if i < n && cells[i] == 0x2814 { i += 1 }
                if i < n && currentTones[cells[i]] != nil { i += 1 }
                currentSyllables.append(Syllable("ta", tone: 1, fixedHanzi: "它"))
                continue
            }

            // Latin indicators: ⠠ (capital letter / ⠠⠠ caps word) or ⠰ (letter sign before Latin letters)
            if cell == 0x2820, i + 1 < n {
                if cells[i + 1] == 0x2820, i + 2 < n, brailleLatin[cells[i + 2]] != nil {
                    flushSyllables()
                    i += 2
                    var word = ""
                    while i < n, let ch = brailleLatin[cells[i]] {
                        word.append(ch.uppercased())
                        i += 1
                    }
                    tokens.append(.latin(word))
                    continue
                } else if let first = brailleLatin[cells[i + 1]] {
                    flushSyllables()
                    i += 2
                    var word = first.uppercased()
                    while i < n, let ch = brailleLatin[cells[i]] {
                        word.append(ch)
                        i += 1
                    }
                    tokens.append(.latin(word))
                    continue
                }
            }
            if cell == 0x2830, i + 1 < n, isLatinWordRun(cells, startingAt: i + 1) {
                flushSyllables()
                i += 1
                var word = ""
                while i < n, let ch = brailleLatin[cells[i]] {
                    word.append(ch)
                    i += 1
                }
                tokens.append(.latin(word))
                continue
            }

            // Single-cell punctuation (disjoint from all initials, finals, and tones)
            switch cell {
            case 0x2810: // ⠐
                flushSyllables()
                tokens.append(.punctuation(hanzi: "，", pinyin: ",", consumesFollowingSpaceInHanzi: true))
                i += 1; continue
            case 0x2808: // ⠈
                flushSyllables()
                tokens.append(.punctuation(hanzi: "、", pinyin: "、", consumesFollowingSpaceInHanzi: true))
                i += 1; continue
            case 0x2830: // ⠰
                flushSyllables()
                tokens.append(.punctuation(hanzi: "。", pinyin: ".", consumesFollowingSpaceInHanzi: true))
                i += 1; continue
            case 0x2824: // ⠤
                flushSyllables()
                let isColon = !currentSyllables.isEmpty || (tokens.last.map {
                    if case .syllables = $0 { return true }
                    return false
                } ?? false)
                let followedByBreak = (i + 1 == n || cells[i + 1] == 0x2800)
                if isColon && followedByBreak {
                    tokens.append(.punctuation(hanzi: "：", pinyin: ":", consumesFollowingSpaceInHanzi: true))
                } else {
                    tokens.append(.punctuation(hanzi: "-", pinyin: "-", consumesFollowingSpaceInHanzi: false))
                }
                i += 1; continue
            case 0x2818: // ⠘
                flushSyllables()
                let mark = openDoubleQuote ? "“" : "”"
                let consume = !openDoubleQuote
                openDoubleQuote.toggle()
                tokens.append(.punctuation(hanzi: mark, pinyin: "\"", consumesFollowingSpaceInHanzi: consume))
                i += 1; continue
            default:
                break
            }

            // Syllables: initial + final (+ optional tone)
            if let ini = currentInitials[cell] {
                if i + 1 < n, let fin = currentFinals[cells[i + 1]] {
                    let py = combineInitialAndFinal(ini, fin)
                    i += 2
                    let tone = i < n ? currentTones[cells[i]] : nil
                    if tone != nil { i += 1 }
                    currentSyllables.append(Syllable(py, tone: tone))
                    continue
                }
                if standaloneInitialSyllables.contains(ini) {
                    i += 1
                    let tone = i < n ? currentTones[cells[i]] : nil
                    if tone != nil { i += 1 }
                    currentSyllables.append(Syllable(ini + "i", tone: tone))
                    continue
                }
                // CBS shorthands: ⠙ 的, ⠍ 么, ⠝ 你, ⠞ 他, ⠞⠁ 她
                switch cell {
                case 0x2819: // ⠙
                    i += 1
                    currentSyllables.append(Syllable("de", tone: nil, fixedHanzi: "的"))
                    continue
                case 0x280D: // ⠍
                    i += 1
                    currentSyllables.append(Syllable("me", tone: nil, fixedHanzi: "么"))
                    continue
                case 0x281D: // ⠝
                    i += 1
                    currentSyllables.append(Syllable("ni", tone: 3, fixedHanzi: "你"))
                    continue
                case 0x281E: // ⠞ / ⠞⠁
                    i += 1
                    if i < n && cells[i] == 0x2801 {
                        i += 1
                        currentSyllables.append(Syllable("ta", tone: 1, fixedHanzi: "她"))
                    } else {
                        currentSyllables.append(Syllable("ta", tone: 1, fixedHanzi: "他"))
                    }
                    continue
                default:
                    break
                }
            }

            // Zero-initial final (+ optional tone)
            if let fin = currentFinals[cell] {
                let py = combineInitialAndFinal("", fin)
                i += 1
                let tone = i < n ? currentTones[cells[i]] : nil
                if tone != nil { i += 1 }
                currentSyllables.append(Syllable(py, tone: tone))
                continue
            }

            // Unmatched / isolated indicator cell: retain original Braille cell visibly
            flushSyllables()
            if let scalar = Unicode.Scalar(cell) {
                tokens.append(.raw(String(scalar)))
            }
            i += 1
        }

        flushSyllables()
        return tokens
    }

    private static func isLatinWordRun(_ cells: [UInt32], startingAt start: Int) -> Bool {
        var j = start
        guard j < cells.count, brailleLatin[cells[j]] != nil else { return false }
        while j < cells.count, brailleLatin[cells[j]] != nil { j += 1 }
        return j == cells.count || cells[j] == 0x2800
    }

    // MARK: - Two-Cell Chinese Braille (双拼盲文, GB/T 15720-2008)

    private static let twoCellInitials: [UInt32: (ini: String, med: String)] = [
        0x2801: ("g", ""),   0x2803: ("h", ""),   0x2805: ("k", ""),   0x2807: ("l", ""),
        0x2809: ("zh", ""),  0x280A: ("b", ""),   0x280B: ("sh", ""),  0x280C: ("d", ""),
        0x280D: ("ch", ""),  0x280E: ("t", ""),   0x280F: ("n", ""),   0x2811: ("j", "i"),
        0x2812: ("", "i"),   0x2813: ("x", "i"),  0x2814: ("r", ""),   0x2815: ("q", "i"),
        0x2816: ("f", ""),   0x2817: ("l", "i"),  0x2819: ("z", ""),   0x281A: ("b", "i"),
        0x281B: ("s", ""),   0x281C: ("d", "i"),  0x281D: ("c", ""),   0x281E: ("t", "i"),
        0x281F: ("n", "i"),  0x2821: ("g", "u"),  0x2822: ("", "u"),   0x2823: ("h", "u"),
        0x2825: ("k", "u"),  0x2826: ("p", ""),   0x2827: ("l", "u"),  0x2829: ("zh", "u"),
        0x282A: ("m", ""),   0x282B: ("sh", "u"), 0x282C: ("d", "u"),  0x282D: ("ch", "u"),
        0x282E: ("t", "u"),  0x282F: ("n", "u"),  0x2831: ("j", "ü"),  0x2832: ("", "ü"),
        0x2833: ("x", "ü"),  0x2834: ("r", "u"),  0x2835: ("q", "ü"),  0x2836: ("p", "i"),
        0x2837: ("l", "ü"),  0x2839: ("z", "u"),  0x283A: ("m", "i"),  0x283B: ("s", "u"),
        0x283D: ("c", "u"),  0x283E: ("", ""),    0x283F: ("n", "ü"),
    ]

    private static let twoCellFinals: [UInt32: (rime: String, tone: Int?)] = [
        // en
        0x2805: ("en", 1),  0x2821: ("en", 2),  0x2825: ("en", 3),  0x2801: ("en", 4),  0x2802: ("en", nil),
        // empty rime (i / u / ü / -i)
        0x2807: ("", 1),    0x2823: ("", 2),    0x2827: ("", 3),    0x2803: ("", 4),    0x2806: ("", nil),
        // ou
        0x280D: ("ou", 1),  0x2829: ("ou", 2),  0x282D: ("ou", 3),  0x2809: ("ou", 4),  0x2812: ("ou", nil),
        // e / o
        0x280E: ("e", 1),   0x282A: ("e", 2),   0x282E: ("e", 3),   0x280A: ("e", 4),   0x2814: ("e", nil),
        // an
        0x280F: ("an", 1),  0x282B: ("an", 2),  0x282F: ("an", 3),  0x280B: ("an", 4),  0x2816: ("an", nil),
        // ei (uses dots 5/6 for tone)
        0x281C: ("ei", 1),  0x282C: ("ei", 2),  0x283C: ("ei", 3),  0x280C: ("ei", 4),  0x2804: ("ei", nil),
        // eng
        0x2815: ("eng", 1), 0x2831: ("eng", 2), 0x2835: ("eng", 3), 0x2811: ("eng", 4), 0x2822: ("eng", nil),
        // ao
        0x2817: ("ao", 1),  0x2833: ("ao", 2),  0x2837: ("ao", 3),  0x2813: ("ao", 4),  0x2826: ("ao", nil),
        // ang
        0x281D: ("ang", 1), 0x2839: ("ang", 2), 0x283D: ("ang", 3), 0x2819: ("ang", 4), 0x2832: ("ang", nil),
        // a (or er after r)
        0x281E: ("a", 1),   0x283A: ("a", 2),   0x283E: ("a", 3),   0x281A: ("a", 4),   0x2834: ("a", nil),
        // ai
        0x281F: ("ai", 1),  0x283B: ("ai", 2),  0x283F: ("ai", 3),  0x281B: ("ai", 4),  0x2836: ("ai", nil),
    ]

    private static let twoCellIMap: [String: String] = [
        "": "i", "a": "ia", "e": "ie", "ao": "iao", "ou": "iu",
        "an": "ian", "en": "in", "ang": "iang", "eng": "ing",
    ]
    private static let twoCellUMap: [String: String] = [
        "": "u", "a": "ua", "e": "uo", "ai": "uai", "ei": "ui",
        "an": "uan", "en": "un", "ang": "uang", "eng": "ong",
    ]
    private static let twoCellVMap: [String: String] = [
        "": "ü", "e": "üe", "an": "üan", "en": "ün", "eng": "iong",
    ]

    private static func combineTwoCell(ini: String, med: String, rime: String) -> String? {
        if ini == "r" && med.isEmpty && rime == "a" { return "er" }
        switch med {
        case "":
            if rime.isEmpty {
                if standaloneInitialSyllables.contains(ini) { return ini + "i" }
                if ini == "b" || ini == "p" || ini == "m" || ini == "f" { return ini + "u" }
                return nil
            }
            let fin = (ini == "b" || ini == "p" || ini == "m" || ini == "f") && rime == "e" ? "o" : rime
            return ini + fin
        case "i":
            guard let fin = twoCellIMap[rime] else { return nil }
            return ini.isEmpty ? (zeroInitialMap[fin] ?? fin) : (ini + fin)
        case "u":
            guard let fin = twoCellUMap[rime] else { return nil }
            return ini.isEmpty ? (zeroInitialMap[fin] ?? fin) : (ini + fin)
        case "ü":
            guard var fin = twoCellVMap[rime] else { return nil }
            if ini.isEmpty { return zeroInitialMap[fin] ?? fin }
            if (ini == "j" || ini == "q" || ini == "x") && fin.hasPrefix("ü") {
                fin = "u" + fin.dropFirst()
            }
            return ini + fin
        default:
            return nil
        }
    }

    private static func tokenizeTwoCell(_ cells: [UInt32]) -> [Token] {
        var tokens: [Token] = []
        var currentSyllables: [Syllable] = []
        var i = 0
        let n = cells.count

        func flushSyllables() {
            if !currentSyllables.isEmpty {
                tokens.append(.syllables(currentSyllables))
                currentSyllables.removeAll(keepingCapacity: true)
            }
        }

        while i < n {
            let cell = cells[i]
            let prevIsBoundary = (i == 0 || cells[i - 1] == 0x2800)
            let nextIsBoundary = (i + 1 == n || cells[i + 1] == 0x2800)

            if cell == 0x2800 {
                flushSyllables()
                var j = i + 1
                while j < n && cells[j] == 0x2800 { j += 1 }
                tokens.append(.space(j - i))
                i = j
                continue
            }

            // Standalone Two-cell shorthands: ⠌ = 的, ⠋ = 是
            if prevIsBoundary && nextIsBoundary {
                if cell == 0x280C {
                    currentSyllables.append(Syllable("de", tone: nil, fixedHanzi: "的"))
                    i += 1; continue
                }
                if cell == 0x280B {
                    currentSyllables.append(Syllable("shi", tone: 4, fixedHanzi: "是"))
                    i += 1; continue
                }
            }

            // Numbers: ⠼ + digits
            if cell == 0x283C, i + 1 < n, brailleDigits[cells[i + 1]] != nil {
                flushSyllables()
                i += 1
                var number = ""
                while i < n {
                    if let digit = brailleDigits[cells[i]] {
                        number.append(digit); i += 1
                    } else if (cells[i] == 0x2832 || cells[i] == 0x2804),
                              i + 1 < n, brailleDigits[cells[i + 1]] != nil {
                        number.append("."); i += 1
                    } else {
                        break
                    }
                }
                tokens.append(.number(number))
                continue
            }

            // Multi-cell punctuation (Two-cell conventions per zhcn-g2.ctb)
            if i + 2 < n,
               (cells[i] == 0x2810 && cells[i + 1] == 0x2810 && cells[i + 2] == 0x2810) ||
               (cells[i] == 0x2820 && cells[i + 1] == 0x2820 && cells[i + 2] == 0x2820) {
                flushSyllables()
                tokens.append(.punctuation(hanzi: "……", pinyin: "...", consumesFollowingSpaceInHanzi: true))
                i += 3; continue
            }
            if i + 1 < n {
                let pair = (cells[i], cells[i + 1])
                switch pair {
                case (0x2810, 0x2806): // ⠐⠆
                    flushSyllables()
                    tokens.append(.punctuation(hanzi: "。", pinyin: ".", consumesFollowingSpaceInHanzi: true))
                    i += 2; continue
                case (0x2810, 0x2804): // ⠐⠄
                    flushSyllables()
                    tokens.append(.punctuation(hanzi: "？", pinyin: "?", consumesFollowingSpaceInHanzi: true))
                    i += 2; continue
                case (0x2830, 0x2802): // ⠰⠂
                    flushSyllables()
                    tokens.append(.punctuation(hanzi: "！", pinyin: "!", consumesFollowingSpaceInHanzi: true))
                    i += 2; continue
                case (0x2830, 0x2804): // ⠰⠄ (opening double quote in zhcn-g2)
                    flushSyllables()
                    tokens.append(.punctuation(hanzi: "“", pinyin: "“", consumesFollowingSpaceInHanzi: false))
                    i += 2; continue
                case (0x2820, 0x2806): // ⠠⠆ (closing double quote in zhcn-g2)
                    flushSyllables()
                    tokens.append(.punctuation(hanzi: "”", pinyin: "”", consumesFollowingSpaceInHanzi: true))
                    i += 2; continue
                case (0x2830, 0x2824): // ⠰⠤
                    flushSyllables()
                    tokens.append(.punctuation(hanzi: "（", pinyin: "(", consumesFollowingSpaceInHanzi: false))
                    i += 2; continue
                case (0x2824, 0x2806): // ⠤⠆
                    flushSyllables()
                    tokens.append(.punctuation(hanzi: "）", pinyin: ")", consumesFollowingSpaceInHanzi: true))
                    i += 2; continue
                case (0x2820, 0x2824): // ⠠⠤
                    flushSyllables()
                    tokens.append(.punctuation(hanzi: "——", pinyin: "——", consumesFollowingSpaceInHanzi: false))
                    i += 2; continue
                case (0x2810, 0x2824): // ⠐⠤
                    flushSyllables()
                    tokens.append(.punctuation(hanzi: "《", pinyin: "《", consumesFollowingSpaceInHanzi: false))
                    i += 2; continue
                case (0x2824, 0x2802): // ⠤⠂
                    flushSyllables()
                    tokens.append(.punctuation(hanzi: "》", pinyin: "》", consumesFollowingSpaceInHanzi: true))
                    i += 2; continue
                case (0x2820, 0x2804): // ⠠⠄
                    flushSyllables()
                    tokens.append(.punctuation(hanzi: "：", pinyin: ":", consumesFollowingSpaceInHanzi: true))
                    i += 2; continue
                default:
                    break
                }
            }

            // Latin indicators
            if cell == 0x2820, i + 1 < n, let first = brailleLatin[cells[i + 1]] {
                flushSyllables()
                i += 2
                var word = first.uppercased()
                while i < n, let ch = brailleLatin[cells[i]] {
                    word.append(ch); i += 1
                }
                tokens.append(.latin(word))
                continue
            }
            if cell == 0x2830, i + 1 < n, isLatinWordRun(cells, startingAt: i + 1) {
                flushSyllables()
                i += 1
                var word = ""
                while i < n, let ch = brailleLatin[cells[i]] {
                    word.append(ch); i += 1
                }
                tokens.append(.latin(word))
                continue
            }

            // ⠈ prefix before Two-cell syllable (e.g. ⠈⠎⠞ = 她)
            if cell == 0x2808, i + 2 < n,
               let c1 = twoCellInitials[cells[i + 1]],
               let c2 = twoCellFinals[cells[i + 2]],
               let py = combineTwoCell(ini: c1.ini, med: c1.med, rime: c2.rime) {
                let fixed: String? = (cells[i + 1] == 0x280E && cells[i + 2] == 0x281E) ? "她" : nil
                currentSyllables.append(Syllable(py, tone: c2.tone, fixedHanzi: fixed))
                i += 3
                continue
            }

            // Single-cell punctuation (cells not in twoCellInitials)
            switch cell {
            case 0x2810: // ⠐
                flushSyllables()
                tokens.append(.punctuation(hanzi: "，", pinyin: ",", consumesFollowingSpaceInHanzi: true))
                i += 1; continue
            case 0x2830: // ⠰
                flushSyllables()
                tokens.append(.punctuation(hanzi: "；", pinyin: ";", consumesFollowingSpaceInHanzi: true))
                i += 1; continue
            case 0x2808: // ⠈
                flushSyllables()
                tokens.append(.punctuation(hanzi: "、", pinyin: "、", consumesFollowingSpaceInHanzi: true))
                i += 1; continue
            case 0x2824: // ⠤
                flushSyllables()
                tokens.append(.punctuation(hanzi: "-", pinyin: "-", consumesFollowingSpaceInHanzi: false))
                i += 1; continue
            default:
                break
            }

            // Standard Two-cell syllable: cell1 (initial+medial) + cell2 (final+tone)
            if let c1 = twoCellInitials[cell], i + 1 < n, let c2 = twoCellFinals[cells[i + 1]],
               let py = combineTwoCell(ini: c1.ini, med: c1.med, rime: c2.rime) {
                currentSyllables.append(Syllable(py, tone: c2.tone))
                i += 2
                continue
            }

            // Unmatched / isolated cell
            flushSyllables()
            if let scalar = Unicode.Scalar(cell) {
                tokens.append(.raw(String(scalar)))
            }
            i += 1
        }

        flushSyllables()
        return tokens
    }

    // MARK: - Pinyin Rendering

    private static let toneMarkVowels: [Character: [Character]] = [
        "a": ["ā", "á", "ǎ", "à"],
        "e": ["ē", "é", "ě", "è"],
        "i": ["ī", "í", "ǐ", "ì"],
        "o": ["ō", "ó", "ǒ", "ò"],
        "u": ["ū", "ú", "ǔ", "ù"],
        "ü": ["ǖ", "ǘ", "ǚ", "ǜ"],
    ]

    private static func formatSyllablePinyin(_ pinyin: String, tone: Int?) -> String {
        guard let tone, (1...4).contains(tone) else { return pinyin }
        let idx = tone - 1
        var chars = Array(pinyin)
        if let pos = chars.firstIndex(of: "a") {
            chars[pos] = toneMarkVowels["a"]![idx]
            return String(chars)
        }
        if let pos = chars.firstIndex(of: "e") {
            chars[pos] = toneMarkVowels["e"]![idx]
            return String(chars)
        }
        for i in 0..<(chars.count - 1) where chars[i] == "o" && chars[i + 1] == "u" {
            chars[i] = toneMarkVowels["o"]![idx]
            return String(chars)
        }
        for i in stride(from: chars.count - 1, through: 0, by: -1) {
            if let marks = toneMarkVowels[chars[i]] {
                chars[i] = marks[idx]
                return String(chars)
            }
        }
        return pinyin
    }

    private static func renderPinyin(_ tokens: [Token]) -> String {
        var out = ""
        for token in tokens {
            switch token {
            case .syllables(let syls):
                for (index, syl) in syls.enumerated() {
                    if index > 0, let first = syl.pinyin.first,
                       first == "a" || first == "e" || first == "o" {
                        out.append("'")
                    }
                    out += formatSyllablePinyin(syl.pinyin, tone: syl.tone)
                }
            case .space(let count):
                out += String(repeating: " ", count: count)
            case .number(let digits):
                out += digits
            case .latin(let word):
                out += word
            case .punctuation(_, let pinyin, _):
                out += pinyin
            case .raw(let raw):
                out += raw
            }
        }
        return out
    }

    // MARK: - Simplified Chinese (Hanzi) Viterbi Conversion

    private static func renderSimplified(_ tokens: [Token]) -> String {
        var out = ""
        for (idx, token) in tokens.enumerated() {
            switch token {
            case .syllables(let syls):
                out += convertSyllablesToHanzi(syls)
            case .space(let count):
                // Preserve leading indentation, trailing spaces, and multi-space gaps.
                // Collapse a single Braille word-separator space between Chinese tokens
                // or right after full-width Chinese punctuation.
                let isLeading = idx == 0
                let isTrailing = idx == tokens.count - 1
                if isLeading || isTrailing || count >= 2 {
                    out += String(repeating: " ", count: count)
                } else {
                    let prev = tokens[idx - 1]
                    let next = tokens[idx + 1]
                    let dropSpace: Bool
                    switch (prev, next) {
                    case (.syllables, .syllables), (.syllables, .punctuation), (.syllables, .number), (.number, .syllables):
                        dropSpace = true
                    case (.punctuation(_, _, let consumes), _):
                        dropSpace = consumes
                    default:
                        dropSpace = false
                    }
                    if !dropSpace {
                        out.append(" ")
                    }
                }
            case .number(let digits):
                out += digits
            case .latin(let word):
                out += word
            case .punctuation(let hanzi, _, _):
                out += hanzi
            case .raw(let raw):
                out += raw
            }
        }
        return out
    }

    private static func convertSyllablesToHanzi(_ syllables: [Syllable]) -> String {
        let n = syllables.count
        guard n > 0 else { return "" }

        // Split around syllables that carry a fixed shorthand Hanzi (e.g. 她/它) unless
        // a multi-syllable word in the lexicon uses them (e.g. 他们, 怎么, 你好, 真的).
        var bestScore = [Double](repeating: -.infinity, count: n + 1)
        var backPointer = [Int](repeating: 0, count: n + 1)
        var chosenWord = [String](repeating: "", count: n + 1)
        bestScore[0] = 0

        for i in 0..<n {
            let baseScore = bestScore[i]
            guard baseScore.isFinite else { continue }

            // Explicit fixed shorthand (for single-syllable span, e.g. 她/它/的/么/你/他)
            if let fixed = syllables[i].fixedHanzi {
                // Strong unigram prior for the exact shorthand character.
                let score = baseScore + (12.0 - logTotalFreq)
                if score > bestScore[i + 1] {
                    bestScore[i + 1] = score
                    backPointer[i + 1] = i
                    chosenWord[i + 1] = fixed
                }
            }

            let maxLen = min(4, n - i)
            var key = ""
            for len in 1...maxLen {
                if len > 1 { key.append("'") }
                key += syllables[i + len - 1].pinyin

                // If any syllable inside a multi-syllable span is 她/它 (explicitly disambiguated
                // via dot-4 or dot-1 suffix), only allow lexicon words containing that exact character.
                let requiredChars: [(Int, Character)] = (0..<len).compactMap { offset in
                    guard let fixed = syllables[i + offset].fixedHanzi,
                          fixed == "她" || fixed == "它",
                          let ch = fixed.first else { return nil }
                    return (offset, ch)
                }

                guard let candidates = lexicon[key] else { continue }
                var spanBestWord: String?
                var spanBestScore = -Double.infinity

                for entry in candidates {
                    if !requiredChars.isEmpty {
                        let wordChars = Array(entry.word)
                        let matchesFixed = requiredChars.allSatisfy { offset, ch in
                            offset < wordChars.count && wordChars[offset] == ch
                        }
                        if !matchesFixed { continue }
                    }
                    var tonePenalty = 0.0
                    for offset in 0..<len {
                        if let obsTone = syllables[i + offset].tone,
                           offset < entry.tones.count {
                            let expTone = Int(entry.tones[offset])
                            if expTone != 0 && obsTone != expTone {
                                tonePenalty -= toneMismatchPenalty
                            }
                        }
                    }
                    let score = Double(entry.logFreqTenths) / 10.0 - logTotalFreq + tonePenalty
                    if score > spanBestScore {
                        spanBestScore = score
                        spanBestWord = entry.word
                    }
                }

                if let word = spanBestWord, baseScore + spanBestScore > bestScore[i + len] {
                    bestScore[i + len] = baseScore + spanBestScore
                    backPointer[i + len] = i
                    chosenWord[i + len] = word
                }
            }

            // Fallback if syllable was not found in the lexicon at all
            if !bestScore[i + 1].isFinite {
                bestScore[i + 1] = baseScore - logTotalFreq - 10.0
                backPointer[i + 1] = i
                chosenWord[i + 1] = formatSyllablePinyin(syllables[i].pinyin, tone: syllables[i].tone)
            }
        }

        var pieces: [String] = []
        var cursor = n
        while cursor > 0 {
            pieces.append(chosenWord[cursor])
            cursor = backPointer[cursor]
        }
        return pieces.reversed().joined()
    }
}
