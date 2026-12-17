import CLouis
import Foundation

public enum BrailleLanguage: String, CaseIterable, Sendable {
    case russian = "ru"
    case english = "en"
    case german = "de"
    case french = "fr"
    case spanish = "es"
    case chinese = "zh"

    public var tables: [BrailleTable] { BrailleTable.allCases.filter { $0.language == self } }
}

public enum BrailleTable: String, CaseIterable, Sendable {
    case russian, englishUncontracted, englishContracted, german, germanPartiallyContracted
    case frenchUncontracted, frenchContracted, spanish
    case chinesePinyin, chineseSimplified, chineseTwoCellPinyin, chineseTwoCellSimplified

    public var language: BrailleLanguage {
        switch self {
        case .russian: .russian
        case .englishUncontracted, .englishContracted: .english
        case .german, .germanPartiallyContracted: .german
        case .frenchUncontracted, .frenchContracted: .french
        case .spanish: .spanish
        case .chinesePinyin, .chineseSimplified, .chineseTwoCellPinyin, .chineseTwoCellSimplified: .chinese
        }
    }

    public var label: String {
        switch self {
        case .russian: "Russian"
        case .englishUncontracted: "English (uncontracted)"
        case .englishContracted: "English (contracted)"
        case .german: "German (uncontracted)"
        case .germanPartiallyContracted: "German (partially contracted)"
        case .frenchUncontracted: "French (uncontracted)"
        case .frenchContracted: "French (contracted)"
        case .spanish: "Spanish"
        case .chinesePinyin: "Chinese (Pinyin)"
        case .chineseSimplified: "Chinese (Simplified)"
        case .chineseTwoCellPinyin: "Chinese two-cell (Pinyin)"
        case .chineseTwoCellSimplified: "Chinese two-cell (Simplified)"
        }
    }

    fileprivate var filename: String? {
        switch self {
        case .russian: "ru-litbrl.ctb"
        case .englishUncontracted: "en-ueb-g1.ctb"
        case .englishContracted: "en-ueb-g2.ctb"
        case .german: "de-g0-detailed.utb"
        case .germanPartiallyContracted: "de-g1-detailed.ctb"
        case .frenchUncontracted: "fr-bfu-comp6.utb"
        case .frenchContracted: "fr-bfu-g2.ctb"
        case .spanish: "es-g1.ctb"
        case .chinesePinyin, .chineseSimplified, .chineseTwoCellPinyin, .chineseTwoCellSimplified: nil
        }
    }
}

/// Liblouis keeps process-wide table caches and working buffers. All calls use this actor.
public actor BrailleTranslator {
    public static let shared = BrailleTranslator()
    public static var hasHanziLexicon: Bool { ChineseBrailleDecoder.hasHanziLexicon }
    private init() {}

    private enum TranslationError: LocalizedError {
        case tableUnavailable, incompleteTranslation

        var errorDescription: String? {
            switch self {
            case .tableUnavailable: "The selected Braille table is unavailable."
            case .incompleteTranslation: "The selected table could not translate the whole line."
            }
        }
    }

    public func translate(_ transcript: String, using table: BrailleTable) throws -> String {
        switch table {
        case .chinesePinyin:
            return try ChineseBrailleDecoder.translate(transcript, scheme: .current, output: .pinyin)
        case .chineseSimplified:
            return try ChineseBrailleDecoder.translate(transcript, scheme: .current, output: .simplified)
        case .chineseTwoCellPinyin:
            return try ChineseBrailleDecoder.translate(transcript, scheme: .twoCell, output: .pinyin)
        case .chineseTwoCellSimplified:
            return try ChineseBrailleDecoder.translate(transcript, scheme: .twoCell, output: .simplified)
        case .russian, .englishUncontracted, .englishContracted, .german, .germanPartiallyContracted,
             .frenchUncontracted, .frenchContracted, .spanish:
            break
        }
        guard let filename = table.filename,
              let url = Bundle.module.url(forResource: filename, withExtension: nil,
                                          subdirectory: "Tables") else {
            throw TranslationError.tableUnavailable
        }
        let path = url.path
        var text = ""
        var cells: [widechar] = []
        // The recognizer emits ASCII spaces between words. In dotsIO a literal space
        // would be interpreted as dot 6, so pass a blank cell to the table instead.
        for scalar in transcript.unicodeScalars {
            switch scalar.value {
            case 0x20: cells.append(0x2800)
            case 0x2800...0x28FF: cells.append(scalar.value)
            default:
                text += try backTranslate(cells, tablePath: path)
                cells.removeAll(keepingCapacity: true)
                text.unicodeScalars.append(scalar)
            }
        }
        text += try backTranslate(cells, tablePath: path)
        return text
    }

    private func backTranslate(_ cells: [widechar], tablePath: String) throws -> String {
        try Task.checkCancellation()
        guard !cells.isEmpty else { return "" }
        // Leave room for contracted words and the dot-number escapes for undefined cells.
        guard cells.count < Int(Int32.max) / 32 else { throw TranslationError.incompleteTranslation }
        let capacity = (cells.count + 1) * 32
        var consumed = Int32(cells.count)
        var written = Int32(capacity)
        var output = [widechar](repeating: 0, count: capacity)
        var sourcePositions = [Int32](repeating: 0, count: capacity)
        let mode = Int32(dotsIO.rawValue | ucBrl.rawValue)
        let success = lou_backTranslate(tablePath, cells, &consumed, &output, &written,
                                        nil, nil, nil, &sourcePositions, nil, mode)
        guard success == 1, consumed == cells.count, written >= 0, written < capacity else {
            throw TranslationError.incompleteTranslation
        }
        let end = Int(written)
        var text = ""
        var start = 0
        while start < end {
            let position = Int(sourcePositions[start])
            guard cells.indices.contains(position) else { throw TranslationError.incompleteTranslation }
            // A contraction or an undefined-cell escape can produce several scalars
            // for a single source position.
            var next = start + 1
            while next < end && sourcePositions[next] == sourcePositions[start] { next += 1 }
            let piece = String(decoding: output[start..<next], as: UTF32.self)
            let isEscape = piece.count > 2 && piece.first == "\\" && piece.last == "/"
                && piece.dropFirst().dropLast().allSatisfy { ("0"..."8").contains($0) }
            let nonprinting = piece.unicodeScalars.contains {
                switch $0.properties.generalCategory {
                case .control, .format, .privateUse, .unassigned: true
                default: false
                }
            }
            if isEscape || nonprinting {
                let nextPosition = next < end ? Int(sourcePositions[next]) : cells.endIndex
                let stop = min(cells.endIndex, max(position + 1, nextPosition))
                text += String(decoding: cells[position..<stop], as: UTF32.self)
            } else {
                text += piece
            }
            start = next
        }

        // A line containing only a mode indicator can legally translate to nothing.
        // Keep it available to someone checking the reader's output against the page.
        if text.allSatisfy(\.isWhitespace), cells.contains(where: { $0 != 0x2800 }) {
            return String(decoding: cells, as: UTF32.self).replacingOccurrences(of: "⠀", with: " ")
        }
        // Some literary tables insert a space after a comma even at the end of a line.
        // Keep only the trailing blanks actually present on the page.
        while text.last == " " { text.removeLast() }
        text += String(repeating: " ", count: cells.reversed().prefix(while: { $0 == 0x2800 }).count)
        return text
    }
}
