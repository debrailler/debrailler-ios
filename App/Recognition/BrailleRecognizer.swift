import CoreGraphics
import Foundation
import PageRectification

enum PageSideMode: String, CaseIterable, Identifiable, Sendable {
    case unknown, single, double
    var id: Self { self }
}

protocol BrailleRecognizer: Sendable {
    func detectCorners(in image: CGImage) async -> PageCorners?

    /// Receives an upright original. Progress callbacks run on the recognition worker.
    func recognize(image: CGImage, mode: PageSideMode, selection: PageCornerSelection,
                   orientation: PageOrientation,
                   progress: @escaping @Sendable (Double) -> Void) async throws -> BrailleResult
}

extension BrailleRecognizer {
    func recognize(image: CGImage, mode: PageSideMode, selection: PageCornerSelection = .automatic,
                   progress: @escaping @Sendable (Double) -> Void) async throws -> BrailleResult {
        try await recognize(image: image, mode: mode, selection: selection, orientation: .automatic, progress: progress)
    }
}

struct BrailleCell: Codable, Sendable {
    var center: [Double]
    let dots: Int
    let score: Double
    let line: Int
    let col: Int
    let side: String
    /// Natural-scene detector bounds in the upright original, as x0, y0, x1, y1.
    var box: [Double]? = nil
}

struct BrailleDot: Codable, Sendable {
    var xy: [Double]
    let side: String
}

struct BrailleResult: Identifiable, Sendable {
    let id = UUID()
    let text: String
    let width: Int
    let height: Int
    let cells: [BrailleCell]
    let dots: [BrailleDot]
    let quarterTurns: Int
    let orientationRetried: Bool

    init(text: String, width: Int, height: Int, cells: [BrailleCell] = [], dots: [BrailleDot] = [],
         quarterTurns: Int = 0, orientationRetried: Bool = false) {
        self.text = text
        self.width = width
        self.height = height
        self.cells = cells
        self.dots = dots
        self.quarterTurns = quarterTurns
        self.orientationRetried = orientationRetried
    }
}

enum RecognitionError: LocalizedError {
    case invalidImage, imageTooLarge, modelUnavailable, invalidModel, invalidResult
    case inference(String)

    var errorDescription: String? {
        switch self {
        case .invalidImage: AppLocale.string("The image could not be opened. Choose another photo or take a new one.")
        case .imageTooLarge: AppLocale.string("This photo exceeds the reader’s image limit. Choose a smaller original or retake it.")
        case .modelUnavailable: AppLocale.string("The Core ML model is missing. Install a build that includes the model.")
        case .invalidModel: AppLocale.string("This model is incompatible with the installed reader.")
        case .invalidResult: AppLocale.string("The reader returned an invalid result.")
        case .inference(let message): AppLocale.string("Recognition failed. \(message)")
        }
    }
}
