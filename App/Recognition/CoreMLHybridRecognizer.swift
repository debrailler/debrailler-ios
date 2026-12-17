import CBraille
import CoreGraphics
import CoreML
import DebraillerInference
import Foundation
import OSLog
import PageRectification

actor CoreMLHybridRecognizer: BrailleRecognizer {
    private let bundle: Bundle
    private lazy var rectifier = PageRectifier()
    private var model: MLModel?

    init(bundle: Bundle = .main) { self.bundle = bundle }

    private func load() throws -> MLModel {
        if let model { return model }
        guard let url = bundle.url(forResource: "Hybrid", withExtension: "mlmodelc", subdirectory: "Models") else {
            throw RecognitionError.modelUnavailable
        }
        let settings = try ReaderSettings.load()
        guard settings.document.supports(tileSize: CoreMLTileProvider.tileSize, mapSize: CoreMLTileProvider.mapSize,
                                         heads: CoreMLTileProvider.heads) else {
            throw RecognitionError.invalidModel
        }
        let checkpoint = settings.printedModel.checkpointSha256
        let loaded: MLModel
        do {
            loaded = try CoreMLTileProvider.loadModel(at: url, expectedCheckpointSha256: checkpoint)
        } catch DebraillerInferenceError.invalidModel {
            throw RecognitionError.invalidModel
        }
        model = loaded
        #if DEBUG
        Logger(subsystem: "org.debrailler.research", category: "recognition")
            .debug("Loaded hybrid checkpoint \(checkpoint, privacy: .public)")
        #endif
        return loaded
    }

    func makeTileProvider() throws -> CoreMLTileProvider {
        try CoreMLTileProvider(model: load())
    }

    func detectCorners(in image: CGImage) -> PageCorners? {
        guard !Task.isCancelled, (try? InputAdapter.validate(width: image.width, height: image.height)) != nil else {
            return nil
        }
        return rectifier.detectCorners(in: image)
    }

    func recognize(image: CGImage, mode: PageSideMode, selection: PageCornerSelection,
                   orientation: PageOrientation,
                   progress: @escaping @Sendable (Double) -> Void) async throws -> BrailleResult {
        try Task.checkCancellation()
        try InputAdapter.validate(width: image.width, height: image.height)
        let provider = try makeTileProvider()
        let page = try rectifier.prepare(image, orientation: .up, selection: selection)
        let w = page.image.width, h = page.image.height
        let pixels = try InputAdapter.rgba(page.image, width: w, height: h)
        let side: Int32
        switch mode {
        case .unknown: side = Int32(DB_SIDE_UNKNOWN)
        case .single: side = Int32(DB_SIDE_SINGLE)
        case .double: side = Int32(DB_SIDE_DOUBLE)
        }
        let settings = try ReaderSettings.json()
        progress(0.1)
        let bridge = PrintedReaderBridge(predict: provider.predict, progress: progress)
        let response = bridge.read(pixels: pixels, width: Int32(w), height: Int32(h), side: side,
                                   fullSheet: page.supportsSheetWidth, settings: settings, orientation: orientation)
        if let error = provider.error {
            db_printed_text_free(response.text)
            if case .invalidResult? = error as? DebraillerInferenceError {
                throw RecognitionError.invalidResult
            }
            throw error
        }
        let result = try BrailleResult(decoding: response, release: db_printed_text_free)
        try Task.checkCancellation()
        progress(1)
        guard let corners = page.sourceCorners else { return result }
        return try result.inOriginalImage(width: image.width, height: image.height, corners: corners)
    }
}

extension BrailleResult {
    /// Invert the page homography into the upright original's top-left pixel-center coordinates.
    func inOriginalImage(width originalWidth: Int, height originalHeight: Int, corners: [CGPoint]) throws -> Self {
        guard corners.count == 4 else { throw RecognitionError.invalidResult }
        let q = corners.map { CGPoint(x: $0.x, y: Double(originalHeight) - $0.y) }
        let a = q[0], b = q[1], c = q[2], d = q[3]
        let dx1 = b.x - c.x, dx2 = d.x - c.x, dx3 = a.x - b.x + c.x - d.x
        let dy1 = b.y - c.y, dy2 = d.y - c.y, dy3 = a.y - b.y + c.y - d.y
        let determinant = dx1 * dy2 - dx2 * dy1
        guard abs(determinant) > 1e-9 else { throw RecognitionError.invalidResult }
        let g = (dx3 * dy2 - dx2 * dy3) / determinant, h = (dx1 * dy3 - dx3 * dy1) / determinant
        func back(_ point: [Double]) -> [Double] {
            let u = (point[0] + 0.5) / Double(width), v = (point[1] + 0.5) / Double(height)
            let divisor = 1 + g * u + h * v
            return [(a.x + (b.x - a.x + g * b.x) * u + (d.x - a.x + h * d.x) * v) / divisor - 0.5,
                    (a.y + (b.y - a.y + g * b.y) * u + (d.y - a.y + h * d.y) * v) / divisor - 0.5]
        }
        let sourceCells = cells.map { cell in
            var moved = cell
            moved.center = back(cell.center)
            return moved
        }
        let sourceDots = dots.map { dot in
            var moved = dot
            moved.xy = back(dot.xy)
            return moved
        }
        return Self(text: text, width: originalWidth, height: originalHeight, cells: sourceCells,
                    dots: sourceDots, quarterTurns: quarterTurns, orientationRetried: orientationRetried)
    }
}
