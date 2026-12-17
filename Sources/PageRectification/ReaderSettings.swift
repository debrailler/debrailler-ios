import Foundation

/// Settings shared by the frozen desktop reader, the Swift front end and the native decoder.
public struct ReaderSettings: Decodable, Sendable {
    /// Midpoint of 84–112 dot intervals across a full 210–280 mm sheet at 2.5 mm spacing.
    public static let sheetWidthDotIntervals = 98.0

    public struct Outline: Decodable, Sendable {
        let minAspect, maxAngleCosine, minAutoArea: Double
    }

    public struct Pitch: Decodable, Sendable {
        public let longEdgePx, patchPx, patchesPerAxis, cellPeriodSamples: Int
        public let backgroundSigmaPx, contrastSigmaPx, minContrastVariance: Double
        public let minSpacingPx, pitchStepPx, maxTiltDeg, tiltStepDeg, flankFraction: Double
        public let minCellPeriod, maxCellPeriod, secondRepeatWeight, columnWeight, cellWeight: Double
    }

    public struct PrintedModel: Decodable, Sendable {
        public let checkpointSha256: String
        let rectoPatternCounts: [Int]
    }

    /// Validate the cross-stage contracts before loading Core ML. The native
    /// stages consume the original JSON, without re-encoding floating-point values.
    public struct Document: Decodable, Sendable {
        struct Reader: Decodable, Sendable {
            let maxEdgePx, tileOverlapPx: Int
            let centerFloor, sparseRetryFloor: Double
        }
        struct Geometry: Decodable, Sendable {
            let minCellPeriod, nominalCellPeriod, maxCellPeriod, maxLocalDeformation: Double
        }
        struct Binding: Decodable, Sendable {
            let strips, minPairs, minPopulatedStrips: Int
            let maxExpansion: Double
        }
        struct Radial: Decodable, Sendable {
            let minVectors: Int
            let maxResultant, minAlignment, minGain, blendBand: Double
        }
        struct Dedup: Decodable, Sendable {
            let minPitchPx, maxPitchPx, pairDistance, subsetDistance, dotDistance: Double
        }
        struct Phase: Decodable, Sendable {
            let minGap, maxGap, overlapGap, shortGap, pageCoherence, gridCoherence: Double
        }
        struct Fusion: Decodable, Sendable {
            let heatPower, bitPower: Int
        }
        let reader: Reader
        let geometry: Geometry
        let binding: Binding
        let radial: Radial
        let dedup: Dedup
        let phase: Phase
        let fusion: Fusion

        public func supports(tileSize: Int, mapSize: Int, heads: Int) -> Bool {
            heads == 9 && mapSize > 0 && tileSize == mapSize * 4 &&
                reader.tileOverlapPx < tileSize && reader.tileOverlapPx.isMultiple(of: 4)
        }

        fileprivate var valid: Bool {
            let fractions = [radial.maxResultant, radial.minAlignment, radial.minGain, radial.blendBand,
                             phase.pageCoherence, phase.gridCoherence]
            return (9...4096).contains(reader.maxEdgePx) && reader.tileOverlapPx > 0 &&
                reader.sparseRetryFloor >= reader.centerFloor &&
                geometry.minCellPeriod > 0 && geometry.minCellPeriod <= geometry.nominalCellPeriod &&
                geometry.nominalCellPeriod <= geometry.maxCellPeriod &&
                geometry.maxLocalDeformation > 0 && geometry.maxLocalDeformation < 1 &&
                binding.minPopulatedStrips >= 2 && binding.minPopulatedStrips <= binding.strips &&
                binding.minPairs > 0 && (1...4).contains(binding.maxExpansion) &&
                radial.minVectors > 0 && fractions.allSatisfy { $0 > 0 && $0 <= 1 } &&
                dedup.minPitchPx > 0 && dedup.maxPitchPx > dedup.minPitchPx &&
                dedup.dotDistance > 0 && dedup.subsetDistance > 0 && dedup.subsetDistance <= dedup.pairDistance &&
                phase.minGap > 0 && phase.minGap < phase.maxGap && phase.overlapGap > 0 &&
                phase.overlapGap <= phase.shortGap && phase.pageCoherence <= phase.gridCoherence &&
                fusion.heatPower == 3 && fusion.bitPower == 2
        }
    }

    public let printedModel: PrintedModel
    public let document: Document
    public let outline: Outline
    public let pitch: Pitch

    public static func load() throws -> Self { try bundled.get() }

    /// Raw resource for the native reader. The Swift and native stages see the same settings.
    public static func json() throws -> String {
        try resource.get()
    }

    private static let resource: Result<String, Error> = Result {
        guard let url = Bundle.module.url(forResource: "reader-settings", withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try String(contentsOf: url, encoding: .utf8)
    }

    private static let bundled: Result<Self, Error> = Result {
        try load(data: Data(json().utf8))
    }

    static func load(data: Data) throws -> Self {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let settings = try decoder.decode(Self.self, from: data)
        let p = settings.pitch, o = settings.outline
        guard settings.document.valid,
              settings.printedModel.rectoPatternCounts.count == 64,
              settings.printedModel.rectoPatternCounts.allSatisfy({ $0 >= 0 }),
              settings.printedModel.checkpointSha256.utf8.count == 64,
              settings.printedModel.checkpointSha256.allSatisfy({ $0.isHexDigit }),
              p.longEdgePx > 0, p.patchPx > 0, p.patchesPerAxis > 0, p.cellPeriodSamples >= 2,
              p.minCellPeriod > 0, p.maxCellPeriod >= p.minCellPeriod,
              p.minSpacingPx > 0, p.pitchStepPx > 0, p.maxTiltDeg >= 0, p.tiltStepDeg > 0,
              p.flankFraction > 0, p.flankFraction < 1, p.backgroundSigmaPx > 0,
              p.contrastSigmaPx > 0, p.minContrastVariance > 0, (0...1).contains(o.minAspect),
              (0...1).contains(o.maxAngleCosine), (0...1).contains(o.minAutoArea) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return settings
    }
}
