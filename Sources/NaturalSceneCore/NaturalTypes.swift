import Foundation

/// The calibrated section of the shared Python/Swift reader-settings.json.
public struct NaturalSceneSettings: Decodable, Sendable {
    public struct Models: Decodable, Sendable {
        public let stage1Package, stage1CheckpointSha256: String
        public let factorizedPackage, factorizedCheckpointSha256: String
        public let hybridPackage, hybridCheckpointSha256: String
    }

    public struct Stage1: Decodable, Sendable {
        public let imgszPx, fallbackImgszPx, fallbackMinBoxes, paragraphMinRows: Int
        public let confThr, iouThr, fallbackConfThr, fallbackSmallHeightFrac, fallbackCoverThr: Double
        public let mergeVOverlapThr, mergeGapHeights, maxHeightRatio: Double
        public let padYFrac, padXFrac, padXMinHeights: Double
        public let paragraphMinAspect, paragraphRowSepHeights, paragraphMaxRowStepHeights: Double
        public let paragraphColQuantile, paragraphMinColWidthHeights, paragraphMinWideOverlap, paragraphMinWideFrac: Double
    }

    public struct Stage2: Decodable, Sendable {
        public let factorizedCandThr, factorizedTileAspectThr, factorizedTileWindowAspect: Double
        public let hybridCandThr, hybridTileAspectThr, hybridTileWindowAspect: Double
        public let tileOverlap, ttaViewConfMargin, ttaMinViewConf, nmsIouThr: Double
        public let cellMatchDistFactor, cellMatchIouThr, borderMarginPx: Double
        public let ensembleWFact, ensembleMatchedThr, ensembleFactSoloThr, ensembleHybSoloThr: Double
        public let ensembleMatchDistFactor, ensembleMatchIouThr: Double

        func threshold(_ arm: SceneArm) -> Double { arm == .factorized ? factorizedCandThr : hybridCandThr }
    }

    public struct Decode: Decodable, Sendable {
        public let spaceGapFactor, singletonThr, rowYTolHeights, bandYTolHeights: Double
        public let regionOverlapAreaThr, regionAdjVOverlapThr, regionAdjHGapHeights: Double
        public let tiltMinSlope, tiltMaxSlope, twinLrMaxDxWidths, twinLrPhaseMargin: Double
        public let columnShiftThr, latticeMaxAnchorErr, latticeAnchorMinScore: Double
        public let latticeAnchorReachPitch, latticeWordGapPitch: Double
    }

    public let models: Models
    public let stage1: Stage1
    public let stage2: Stage2
    public let decode: Decode

    public static func load(json: Data) throws -> Self {
        struct Document: Decodable { let naturalScene: NaturalSceneSettings }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(Document.self, from: json).naturalScene
    }
}

public enum SceneArm: CaseIterable, Sendable { case factorized, hybrid }
public enum SceneView: CaseIterable, Sendable { case orig, hflip, vflip }

/// Channel-major probabilities and box coordinates for a single model input.
public struct SceneTensor: Sendable {
    public let channels, anchors: Int
    public let values: [Float]

    public init(channels: Int, anchors: Int, values: [Float]) throws {
        let (size, overflow) = channels.multipliedReportingOverflow(by: anchors)
        guard channels > 0, anchors > 0, !overflow, values.count == size else {
            throw CocoaError(.coderInvalidValue)
        }
        self.channels = channels
        self.anchors = anchors
        self.values = values
    }

    subscript(_ channel: Int, _ anchor: Int) -> Float { values[channel * anchors + anchor] }
}

public struct SceneCrop: Equatable, Sendable {
    public let x0, y0, x1, y1: Int
    public var width: Int { x1 - x0 }
    public var height: Int { y1 - y0 }

    public init(x0: Int, y0: Int, x1: Int, y1: Int) {
        self.x0 = x0
        self.y0 = y0
        self.x1 = x1
        self.y1 = y1
    }
}

public struct SceneRegion: Equatable, Sendable {
    public var x0, y0, x1, y1, score: Double
    public var width: Double { max(0, x1 - x0) }
    public var height: Double { max(0, y1 - y0) }

    public init(x0: Double, y0: Double, x1: Double, y1: Double, score: Double) {
        self.x0 = x0
        self.y0 = y0
        self.x1 = x1
        self.y1 = y1
        self.score = score
    }

    func intersection(_ b: Self) -> Double {
        max(0, min(x1, b.x1) - max(x0, b.x0)) * max(0, min(y1, b.y1) - max(y0, b.y0))
    }

    func iou(_ b: Self) -> Double {
        let overlap = intersection(b)
        let union = width * height + b.width * b.height - overlap
        return union > 0 ? overlap / union : 0
    }
}

public struct SceneCell: Equatable, Sendable {
    public var x0, y0, x1, y1: Double
    public var mask: Int
    public var score: Double
    public var bitProbs: [Double]
    public var borderDist: Double
    public var cx: Double { (x0 + x1) / 2 }
    public var cy: Double { (y0 + y1) / 2 }
    public var width: Double { max(1, x1 - x0) }
    public var height: Double { max(1, y1 - y0) }

    public init(x0: Double, y0: Double, x1: Double, y1: Double, mask: Int, score: Double,
                bitProbs: [Double] = Array(repeating: 0, count: 6), borderDist: Double = 1e6) {
        precondition(bitProbs.count == 6)
        self.x0 = x0
        self.y0 = y0
        self.x1 = x1
        self.y1 = y1
        self.mask = mask
        self.score = score
        self.bitProbs = bitProbs
        self.borderDist = borderDist
    }

    public func iou(_ b: Self) -> Double {
        let overlap = max(0, min(x1, b.x1) - max(x0, b.x0)) * max(0, min(y1, b.y1) - max(y0, b.y0))
        let union = width * height + b.width * b.height - overlap
        return union > 0 ? overlap / union : 0
    }

    public func offset(x: Double, y: Double) -> Self {
        var copy = self
        copy.x0 += x
        copy.x1 += x
        copy.y0 += y
        copy.y1 += y
        return copy
    }
}

/// Stores the unrounded Python scale separately from the actual raster dimensions.
/// Inverting boxes uses the former even when a detector's source window hits the scale clamp.
public struct SceneCanvas: Sendable {
    public let width, height, sourceWidth, sourceHeight, resizedWidth, resizedHeight, padX, padY: Int
    public let scale: Double

    private init(width: Int, height: Int, sourceWidth: Int, sourceHeight: Int, scale: Double, minimumSize: Int) {
        self.width = width
        self.height = height
        self.sourceWidth = sourceWidth
        self.sourceHeight = sourceHeight
        self.scale = scale
        resizedWidth = min(width, max(minimumSize, Int((Double(sourceWidth) * scale).rounded(.toNearestOrEven))))
        resizedHeight = min(height, max(minimumSize, Int((Double(sourceHeight) * scale).rounded(.toNearestOrEven))))
        padX = (width - resizedWidth) / 2
        padY = (height - resizedHeight) / 2
    }

    public static func region(width: Int, height: Int, size: Int) -> Self {
        let scale = Double(size) / Double(max(1, width, height))
        return Self(width: size, height: size, sourceWidth: width, sourceHeight: height, scale: scale, minimumSize: 1)
    }

    public static func window(width: Int, height: Int, arm: SceneArm) -> Self {
        let (cw, ch, targetH) = arm == .factorized ? (640, 256, 112) : (512, 160, 60)
        let scale = min(Double(targetH) / Double(max(1, height)), Double(cw) / Double(max(1, width)))
        return Self(width: cw, height: ch, sourceWidth: width, sourceHeight: height,
                    scale: min(6, max(0.15, scale)), minimumSize: 4)
    }
}
