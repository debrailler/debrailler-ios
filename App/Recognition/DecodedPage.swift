import CBraille
import Foundation
import OSLog

private struct DecodedPage: Decodable {
    let width, height: Int
    let lines: [String]
    let cells: [BrailleCell]
    let dots: [BrailleDot]
    let policy: String
    let quarterTurns, orientationRetried: Int?
}

extension BrailleResult {
    /// The native decoder owns the UTF-8 buffer until we finish decoding it.
    init(decoding response: DBResult, release: (UnsafeMutablePointer<CChar>?) -> Void = db_text_free) throws {
        defer { release(response.text) }
        guard response.status == DB_OK else {
            let message = response.text.map { String(cString: $0) } ?? "The Braille decoder failed."
            throw RecognitionError.inference(message)
        }
        guard let text = response.text else { throw RecognitionError.invalidResult }
        let data = Data(bytes: text, count: strlen(text))
        guard let page = try? JSONDecoder().decode(DecodedPage.self, from: data),
              page.cells.allSatisfy({ $0.center.count == 2 }), page.dots.allSatisfy({ $0.xy.count == 2 }) else {
            throw RecognitionError.invalidResult
        }
        #if DEBUG
        Logger(subsystem: "org.debrailler.research", category: "recognition")
            .debug("Decoded with policy \(page.policy, privacy: .public)")
        #endif
        self.init(text: page.lines.joined(separator: "\n"), width: page.width, height: page.height,
                  cells: page.cells, dots: page.dots, quarterTurns: page.quarterTurns ?? 0,
                  orientationRetried: page.orientationRetried == 1)
    }
}
