import CoreGraphics
import CoreML
import Foundation
import NaturalSceneCore
import PageRectification

/// The frozen two-stage reader operates in the upright photograph's coordinate system.
actor CoreMLNaturalSceneRecognizer: BrailleRecognizer {
    private let modelDirectory: URL?
    private let computeUnits: MLComputeUnits?
    private var models: [ModelKind: MLModel] = [:]
    private var settings: NaturalSceneSettings?

    init(modelDirectory: URL? = Bundle.main.resourceURL?.appendingPathComponent("Models"),
         computeUnits: MLComputeUnits? = nil) {
        self.modelDirectory = modelDirectory
        self.computeUnits = computeUnits
    }

    nonisolated func detectCorners(in image: CGImage) async -> PageCorners? { nil }

    func recognize(image: CGImage, mode: PageSideMode, selection: PageCornerSelection,
                   orientation: PageOrientation,
                   progress: @escaping @Sendable (Double) -> Void) async throws -> BrailleResult {
        try Task.checkCancellation()
        try InputAdapter.validate(width: image.width, height: image.height)
        let settings = try configuration()
        // Finish Core ML's initial allocations before allocating the full source raster.
        let regionModel = try autoreleasepool { try load(.region, settings: settings) }
        let raster = try NaturalSceneImage(image)
        progress(0)
        let detectedCrops = try detectRegions(in: raster, model: regionModel, settings: settings, progress: progress)
        let isWholeFrameFallback = detectedCrops.isEmpty
        let crops = isWholeFrameFallback
            ? [SceneRegions.wholeFrameFallbackCrop(width: raster.width, height: raster.height)]
            : detectedCrops
        progress(0.25)
        let jobs = crops.filter { $0.width > 0 && $0.height > 0 }.map { crop in
            (crop: crop,
             factorized: SceneCells.tiles(width: crop.width, height: crop.height, arm: .factorized, settings: settings.stage2),
             hybrid: SceneCells.tiles(width: crop.width, height: crop.height, arm: .hybrid, settings: settings.stage2))
        }
        let totalViews = jobs.reduce(0) { $0 + ($1.factorized.count + $1.hybrid.count) * SceneView.allCases.count }
        var completedViews = 0
        var regionsOfCells: [[SceneCell]] = []
        for job in jobs {
            func finishView() {
                completedViews += 1
                progress(0.25 + 0.70 * Double(completedViews) / Double(totalViews))
            }
            let fact = try detectCells(.factorized, windows: job.factorized, crop: job.crop, image: raster,
                                       settings: settings, finishView: finishView)
            let hybrid = try detectCells(.hybrid, windows: job.hybrid, crop: job.crop, image: raster,
                                         settings: settings, finishView: finishView)
            let fused = SceneCells.ensemble(factorized: fact, hybrid: hybrid, settings: settings.stage2)
            regionsOfCells.append(fused.map { $0.offset(x: Double(job.crop.x0), y: Double(job.crop.y0)) })
        }
        try Task.checkCancellation()
        let decoded = NaturalTranscript.decodeScene(regionsOfCells, settings: settings)
        if isWholeFrameFallback && !SceneRegions.acceptsWholeFrameFallback(cellCount: decoded.cells.count) {
            progress(1)
            return BrailleResult(text: "", width: image.width, height: image.height, cells: [])
        }
        let cells = zip(decoded.cells, decoded.positions).map { cell, position in
            BrailleCell(center: [cell.cx, cell.cy], dots: cell.mask, score: cell.score, line: position.line,
                        col: position.col, side: "recto", box: [cell.x0, cell.y0, cell.x1, cell.y1])
        }
        try Task.checkCancellation()
        progress(1)
        return BrailleResult(text: decoded.text, width: image.width, height: image.height, cells: cells)
    }

    private func detectRegions(in raster: NaturalSceneImage, model: MLModel, settings: NaturalSceneSettings,
                               progress: (Double) -> Void) throws -> [SceneCrop] {
        let s = settings.stage1
        func regions(size: Int, threshold: Double) throws -> [SceneRegion] {
            try autoreleasepool {
                let canvas = SceneCanvas.region(width: raster.width, height: raster.height, size: size)
                let output = try predict(model, kind: .region, image: raster, crop: raster.bounds, canvas: canvas, view: .orig)
                return SceneRegions.decode(output, canvas: canvas, threshold: threshold, settings: s)
            }
        }
        var primary = try regions(size: s.imgszPx, threshold: s.confThr)
        progress(0.15)
        if SceneRegions.needsFallback(primary, height: raster.height, settings: s) {
            let fallback = try regions(size: s.fallbackImgszPx, threshold: s.fallbackConfThr)
            primary = SceneRegions.protect(primary, fallback: fallback, settings: s)
        }
        return SceneRegions.crops(primary, width: raster.width, height: raster.height, settings: s)
    }

    private func detectCells(_ arm: SceneArm, windows: [Range<Int>], crop: SceneCrop, image: NaturalSceneImage,
                             settings: NaturalSceneSettings, finishView: () -> Void) throws -> [SceneCell] {
        let kind: ModelKind = arm == .factorized ? .factorized : .hybrid
        let model = try load(kind, settings: settings)
        let windowsOfCells = try windows.map { window in
            let tile = SceneCrop(x0: crop.x0 + window.lowerBound, y0: crop.y0,
                                 x1: crop.x0 + window.upperBound, y1: crop.y1)
            let canvas = SceneCanvas.window(width: tile.width, height: tile.height, arm: arm)
            let viewCells = try SceneView.allCases.map { view in
                let output = try predict(model, kind: kind, image: image, crop: tile, canvas: canvas, view: view)
                let decoded = SceneCells.decodeView(output, arm: arm, view: view, canvas: canvas, settings: settings.stage2)
                finishView()
                return decoded
            }
            return SceneCells.fuseViews(viewCells, arm: arm, settings: settings.stage2)
        }
        return SceneCells.stitch(windowsOfCells, tiles: windows, width: crop.width, height: crop.height, settings: settings.stage2)
    }

    private func configuration() throws -> NaturalSceneSettings {
        if let settings { return settings }
        let settings = try NaturalSceneSettings.load(json: Data(ReaderSettings.json().utf8))
        self.settings = settings
        return settings
    }

    static func defaultComputeUnits(forRegion: Bool) -> MLComputeUnits {
        #if os(iOS)
        // The flexible region model stays within the measured iPhone memory budget
        // with GPU compute enabled. Both fixed-shape cell readers allow the Neural Engine.
        return forRegion ? .cpuAndGPU : .cpuAndNeuralEngine
        #else
        return .cpuAndNeuralEngine
        #endif
    }

    private func load(_ kind: ModelKind, settings: NaturalSceneSettings) throws -> MLModel {
        try Task.checkCancellation()
        if let model = models[kind] { return model }
        let contract = kind.contract(settings)
        let basename = URL(fileURLWithPath: contract.package).deletingPathExtension().lastPathComponent
        guard let url = modelDirectory?.appendingPathComponent(basename).appendingPathExtension("mlmodelc"),
              FileManager.default.fileExists(atPath: url.path) else { throw RecognitionError.modelUnavailable }
        let config = MLModelConfiguration()
        config.computeUnits = computeUnits ?? Self.defaultComputeUnits(forRegion: kind == .region)
        let model = try MLModel(contentsOf: url, configuration: config)
        let description = model.modelDescription
        let metadata = description.metadata[.creatorDefinedKey] as? [String: String]
        let input = description.inputDescriptionsByName["rgb"]?.multiArrayConstraint
        let output = description.outputDescriptionsByName["predictions"]?.multiArrayConstraint
        // Check reader compatibility here. Distribution builds separately require
        // exact package hashes and a release receipt for each model.
        guard metadata?["debrailler.checkpoint.sha256"] == contract.sha256,
              metadata?["debrailler.recipe"] == "clean_room_v4",
              metadata?["debrailler.input_hw"] == contract.dimensions,
              let input, input.dataType == .float32, output?.dataType == .float32,
              contract.inputs.allSatisfy({ Self.accepts(shape: $0, input: input) }) else {
            throw RecognitionError.invalidModel
        }
        models[kind] = model
        return model
    }

    private static func accepts(shape: [Int], input: MLMultiArrayConstraint) -> Bool {
        if input.shape.map(\.intValue) == shape { return true }
        switch input.shapeConstraint.type {
        case .enumerated:
            return input.shapeConstraint.enumeratedShapes.contains { $0.map(\.intValue) == shape }
        case .range:
            let ranges = input.shapeConstraint.sizeRangeForDimension
            return ranges.count == shape.count && zip(ranges, shape).allSatisfy { NSLocationInRange($1, $0.rangeValue) }
        default: return false
        }
    }

    private func predict(_ model: MLModel, kind: ModelKind, image: NaturalSceneImage, crop: SceneCrop,
                         canvas: SceneCanvas, view: SceneView) throws -> SceneTensor {
        try Task.checkCancellation()
        return try autoreleasepool {
            let input = try image.tensor(crop: crop, canvas: canvas, view: view, arm: kind.arm)
            let provider = try MLDictionaryFeatureProvider(dictionary: ["rgb": MLFeatureValue(multiArray: input)])
            try Task.checkCancellation()
            let prediction = try model.prediction(from: provider)
            guard let output = prediction.featureValue(for: "predictions")?.multiArrayValue else {
                throw RecognitionError.invalidResult
            }
            return try Self.unpack(output, shape: kind.outputShape(canvas: canvas))
        }
    }

    /// Core ML can vend a noncontiguous MLMultiArray even for a fixed output shape.
    static func unpack(_ array: MLMultiArray, shape: [Int]) throws -> SceneTensor {
        guard array.dataType == .float32, array.shape.map(\.intValue) == shape, shape.first == 1,
              shape.count == 3 || shape.count == 4 else { throw RecognitionError.invalidResult }
        let channels = shape[1], rows = shape.count == 4 ? shape[2] : 1, columns = shape.last!
        var values = [Float](repeating: 0, count: channels * rows * columns)
        array.withUnsafeMutableBufferPointer(ofType: Float.self) { source, strides in
            values.withUnsafeMutableBufferPointer { destination in
                for c in 0..<channels {
                    for row in 0..<rows {
                        let src = c * strides[1] + (shape.count == 4 ? row * strides[2] : 0)
                        let dst = (c * rows + row) * columns
                        if strides.last == 1 {
                            destination.baseAddress!.advanced(by: dst).update(from: source.baseAddress!.advanced(by: src),
                                                                              count: columns)
                        } else {
                            for x in 0..<columns { destination[dst + x] = source[src + x * strides.last!] }
                        }
                    }
                }
            }
        }
        return try SceneTensor(channels: channels, anchors: rows * columns, values: values)
    }
}

private enum ModelKind {
    case region, factorized, hybrid

    var arm: SceneArm? {
        switch self {
        case .region: nil
        case .factorized: .factorized
        case .hybrid: .hybrid
        }
    }

    func contract(_ s: NaturalSceneSettings) -> (package: String, sha256: String, dimensions: String, inputs: [[Int]]) {
        switch self {
        case .region:
            let primary = s.stage1.imgszPx, fallback = s.stage1.fallbackImgszPx
            return (s.models.stage1Package, s.models.stage1CheckpointSha256,
                    "\(primary)x\(primary),\(fallback)x\(fallback)", [[1, 3, primary, primary], [1, 3, fallback, fallback]])
        case .factorized: return (s.models.factorizedPackage, s.models.factorizedCheckpointSha256, "256x640", [[1, 3, 256, 640]])
        case .hybrid: return (s.models.hybridPackage, s.models.hybridCheckpointSha256, "160x512", [[1, 3, 160, 512]])
        }
    }

    func outputShape(canvas: SceneCanvas) -> [Int] {
        switch self {
        case .region, .factorized:
            let anchors = [8, 16, 32].reduce(0) { $0 + (canvas.height / $1) * (canvas.width / $1) }
            return [1, self == .region ? 5 : 11, anchors]
        case .hybrid: return [1, 9, canvas.height / 4, canvas.width / 4]
        }
    }
}
