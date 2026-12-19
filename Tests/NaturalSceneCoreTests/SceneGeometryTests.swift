import Foundation
import NaturalSceneCore
import PageRectification
import XCTest

final class SceneGeometryTests: XCTestCase {
    private func settings() throws -> NaturalSceneSettings {
        try NaturalSceneSettings.load(json: Data(ReaderSettings.json().utf8))
    }

    private func cell(_ x: Double, score: Double = 0.9, bits: [Double] = [1, 0, 0, 0, 0, 0]) -> SceneCell {
        SceneCell(x0: x, y0: 10, x1: x + 12, y1: 30, mask: 1, score: score, bitProbs: bits, borderDist: 10)
    }

    func testCanvasScaleAndTilingMatchTheTrainingInputs() throws {
        let s = try settings().stage2
        let image = SceneCanvas.region(width: 1280, height: 720, size: 960)
        XCTAssertEqual(image.scale, 0.75)
        XCTAssertEqual(image.padY, 210)
        let strip = SceneCanvas.window(width: 197, height: 50, arm: .factorized)
        XCTAssertEqual(strip.scale, 2.24)
        XCTAssertEqual([strip.resizedWidth, strip.resizedHeight, strip.padX, strip.padY], [441, 112, 99, 72])
        let button = SceneCanvas.window(width: 10, height: 8, arm: .hybrid)
        XCTAssertEqual([button.resizedWidth, button.resizedHeight, button.padX, button.padY], [60, 48, 226, 56])
        // Python round ties to even. Both ends of the strip are covered.
        XCTAssertEqual(SceneCells.tiles(width: 700, height: 50, arm: .factorized, settings: s),
                       [0..<350, 228..<578, 350..<700])
        XCTAssertEqual(SceneCells.tiles(width: 500, height: 50, arm: .factorized, settings: s), [0..<500])
        XCTAssertEqual(SceneCells.tiles(width: 500, height: 50, arm: .hybrid, settings: s),
                       [0..<200, 130..<330, 260..<460, 300..<500])
    }

    func testDecodeRegionsSuppressesBeforeUnpaddingAndProtectsPrimaryBoxes() throws {
        let s = try settings().stage1
        let canvas = SceneCanvas.region(width: 200, height: 100, size: 200)
        let raw = try SceneTensor(channels: 5, anchors: 3, values: [
            80, 81, 50, 80, 81, 5, 40, 40, 10, 20, 20, 5, 0.7, 0.6, 0.9
        ])
        let decoded = SceneRegions.decode(raw, canvas: canvas, threshold: s.confThr, settings: s)
        XCTAssertEqual(decoded.count, 1)
        XCTAssertEqual(decoded[0].x0, 60)
        XCTAssertEqual(decoded[0].y0, 20)
        XCTAssertEqual(decoded[0].x1, 100)
        XCTAssertEqual(decoded[0].y1, 40)
        XCTAssertFalse(SceneRegions.needsFallback(decoded, height: 100, settings: s))
        XCTAssertTrue(SceneRegions.needsFallback(decoded, height: 800, settings: s))
        XCTAssertTrue(SceneRegions.needsFallback([], height: 100, settings: s))
        let nested = SceneRegion(x0: 67, y0: 25, x1: 75, y1: 30, score: 0.99)
        let fresh = SceneRegion(x0: 10, y0: 20, x1: 40, y1: 40, score: 0.7)
        XCTAssertEqual(SceneRegions.protect(decoded, fallback: [nested, fresh], settings: s), decoded + [fresh])
        XCTAssertEqual(SceneRegions.pad(decoded[0], width: 200, height: 100, settings: s),
                       SceneCrop(x0: 55, y0: 16, x1: 105, y1: 44))
        XCTAssertEqual(SceneRegions.wholeFrameFallbackCrop(width: 200, height: 100),
                       SceneCrop(x0: 0, y0: 0, x1: 200, y1: 100))
        XCTAssertFalse(SceneRegions.acceptsWholeFrameFallback(cellCount: 0))
        XCTAssertFalse(SceneRegions.acceptsWholeFrameFallback(cellCount: 1))
        XCTAssertTrue(SceneRegions.acceptsWholeFrameFallback(cellCount: 2))
    }

    func testFragmentMergingAndDenseRowCompletion() throws {
        let s = try settings().stage1
        let boxes = [SceneRegion(x0: 5, y0: 2, x1: 30, y1: 12, score: 0.70),
                     SceneRegion(x0: 34, y0: 3, x1: 60, y1: 13, score: 0.75)]
        XCTAssertEqual(SceneRegions.mergeFragments(boxes, settings: s),
                       [SceneRegion(x0: 5, y0: 2, x1: 60, y1: 13, score: 0.75)])
        let rows = (0..<5).map { (i: Int) -> SceneRegion in
            let y = Double(i * 15)
            return SceneRegion(x0: i == 2 ? 35 : 5, y0: y, x1: 91, y1: y + 10, score: 0.7)
        }
        let completed = SceneRegions.completeParagraphs(rows, settings: s)
        XCTAssertEqual(completed.count, 5)
        XCTAssertEqual(completed[2].x0, 5)
        XCTAssertEqual(SceneRegions.completeParagraphs(Array(rows.prefix(4)), settings: s), Array(rows.prefix(4)))
    }

    func testFactorizedNMSAndTTAInvertBeforeCropping() throws {
        let s = try settings().stage2
        let canvas = SceneCanvas.window(width: 224, height: 112, arm: .factorized)
        let tensor = try SceneTensor(channels: 11, anchors: 2, values: [
            260, 261, 120, 121, 20, 20, 24, 24, 0.6, 0.4,
            1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
        ])
        let orig = SceneCells.decodeView(tensor, arm: .factorized, view: .orig, canvas: canvas, settings: s)
        let hflip = SceneCells.decodeView(tensor, arm: .factorized, view: .hflip, canvas: canvas, settings: s)
        let vflip = SceneCells.decodeView(tensor, arm: .factorized, view: .vflip, canvas: canvas, settings: s)
        XCTAssertEqual(orig.map(\.mask), [1])
        XCTAssertEqual(hflip.map(\.mask), [8])
        XCTAssertEqual(vflip.map(\.mask), [4])
        XCTAssertEqual(orig[0].cx, 52)
        XCTAssertEqual(hflip[0].cx, 172)
        XCTAssertEqual(orig[0].cy, 48)
        XCTAssertEqual(vflip[0].cy, 64)
        // Missing two views gives 0.6/3 = 0.20, below the calibrated candidate threshold (0.25).
        XCTAssertTrue(SceneCells.fuseViews([orig, [], []], arm: .factorized, settings: s).isEmpty)
        let fused = SceneCells.fuseViews([orig, orig, []], arm: .factorized, settings: s)
        XCTAssertEqual(fused.map(\.mask), [1])
        XCTAssertEqual(fused[0].score, Double(Float(0.6)) * 2 / 3, accuracy: 1e-10)
    }

    func testHybridLocalPeakWeightsAndReplicatedBorderRejection() throws {
        let s = try settings().stage2
        let canvas = SceneCanvas.window(width: 256, height: 60, arm: .hybrid)
        let count = 40 * 128
        let index = 20 * 128 + 64
        var maps = [Float](repeating: 0, count: 9 * count)
        maps[2 * count] = 0.99 // A peak in the replicated border
        maps[2 * count + index] = 0.8
        maps[2 * count + index + 1] = 0.4
        maps[3 * count + index] = 1
        maps[4 * count + index + 1] = 1
        let tensor = try SceneTensor(channels: 9, anchors: count, values: maps)
        let cells = SceneCells.decodeView(tensor, arm: .hybrid, view: .orig, canvas: canvas, settings: s)
        XCTAssertEqual(cells.map(\.mask), [1])
        XCTAssertEqual([cells[0].cx, cells[0].cy], [130, 32])
        XCTAssertEqual([cells[0].width, cells[0].height], [24, 36])
        XCTAssertEqual(cells[0].bitProbs[0], 0.8 / 1.2007, accuracy: 1e-6)
        XCTAssertEqual(cells[0].bitProbs[1], 0.4 / 1.2007, accuracy: 1e-6)
    }

    func testTileStitchingAndGreedyCrossModelFusion() throws {
        let s = try settings().stage2
        let stitched = SceneCells.stitch([[cell(145), cell(194)], [cell(45)]], tiles: [0..<200, 100..<300],
                                         width: 300, height: 50, settings: s)
        XCTAssertEqual(stitched.map(\.x0), [145])
        let f = cell(20, score: 0.60, bits: [0.2, 0.8, 0.50, 0.2, 0.2, 0.2])
        let h = cell(22, score: 0.80, bits: [0.99, 0.01, 0.50, 0.2, 0.2, 0.2])
        let result = SceneCells.ensemble(factorized: [f, cell(150)], hybrid: [h, cell(220)], settings: s)
        XCTAssertEqual(result.map(\.x0), [20, 150]) // Matched pairs keep the learned factorized geometry.
        XCTAssertEqual(result[0].score, 0.67, accuracy: 1e-10)
        XCTAssertEqual(result[0].mask, 5)
        let faint = SceneCells.ensemble(factorized: [cell(30, score: 0.46)], hybrid: [cell(30, score: 0.26)], settings: s)
        XCTAssertTrue(faint.isEmpty) // A matched pair below threshold cannot reappear as an unpaired cell.
    }
}
