import Foundation
import NaturalSceneCore
import PageRectification
import XCTest

private struct GoldenTensor: Decodable {
    let file: String
    let channels, anchors: Int
    let indices: String?
    func load(_ folder: URL) throws -> SceneTensor {
        let data = try Data(contentsOf: folder.appendingPathComponent(file))
        let values = data.withUnsafeBytes { bytes in
            stride(from: 0, to: bytes.count, by: 4).map {
                Float(bitPattern: UInt32(littleEndian: bytes.loadUnaligned(fromByteOffset: $0, as: UInt32.self)))
            }
        }
        guard let indices else { return try SceneTensor(channels: channels, anchors: anchors, values: values) }
        let encoded = try Data(contentsOf: folder.appendingPathComponent(indices))
        let locations = encoded.withUnsafeBytes { bytes in
            stride(from: 0, to: bytes.count, by: 2).map {
                Int(UInt16(littleEndian: bytes.loadUnaligned(fromByteOffset: $0, as: UInt16.self)))
            }
        }
        guard locations.allSatisfy({ $0 < anchors }), values.count == channels * locations.count else {
            throw CocoaError(.fileReadCorruptFile)
        }
        var decoded = [Float](repeating: 0, count: channels * anchors)
        for channel in 0..<channels {
            for (i, anchor) in locations.enumerated() {
                decoded[channel * anchors + anchor] = values[channel * locations.count + i]
            }
        }
        return try SceneTensor(channels: channels, anchors: anchors, values: decoded)
    }
}
private struct GoldenRegion: Decodable {
    let x0, y0, x1, y1, score: Double
}
private struct GoldenCell: Decodable {
    let x0, y0, x1, y1, score, borderDist: Double
    let mask: Int
    let bitProbs: [Double]
}
private struct GoldenWindow: Decodable {
    let tile: [Int]
    let tensors: [GoldenTensor]
    let views: [[GoldenCell]]
    let fused: [GoldenCell]
}
private struct GoldenArm: Decodable {
    let windows: [GoldenWindow]
    let stitched: [GoldenCell]
}
private struct GoldenCrop: Decodable {
    let box: [Int]
    let factorized, hybrid: GoldenArm
    let fused: [GoldenCell]
}
private struct GoldenPass: Decodable {
    let size: Int
    let tensor: GoldenTensor
    let boxes: [GoldenRegion]
}
private struct GoldenScene: Decodable {
    let width, height: Int
    let passes: [GoldenPass]
    let `protected`, merged, completed: [GoldenRegion]
    let crops: [GoldenCrop]
    let text: String
    let kept: [GoldenCell]
}

/// Replays Python FP32 output without Core ML. All masks, TTA decisions, integer crop edges,
/// positions in the transcript, line breaks and spaces must match. Floating point box/probability
/// arithmetic is compared in native pixels with allowance for NumPy float32 vs Swift Double.
final class GoldenParityTests: XCTestCase {
    func testFrozenPythonStagesOnCleanValidationImages() throws {
        guard let env = ProcessInfo.processInfo.environment["DEBRAILLER_NATURAL_FIXTURES"] else {
            throw XCTSkip("Supply a separately approved parity fixture directory.")
        }
        let dir = URL(fileURLWithPath: env)
        let json = JSONDecoder()
        json.keyDecodingStrategy = .convertFromSnakeCase
        struct Index: Decodable {
            struct Case: Decodable { let id, kind, python: String }
            let cases: [Case]
        }
        let index = try json.decode(Index.self, from: Data(contentsOf: dir.appendingPathComponent("index.json")))
        XCTAssertTrue((12...16).contains(index.cases.count))
        XCTAssertEqual(index.cases.filter { $0.kind.hasPrefix("negative") }.count, 3)
        let s = try NaturalSceneSettings.load(json: Data(ReaderSettings.json().utf8))
        for item in index.cases {
            let folder = dir.appendingPathComponent(item.id)
            let scene = try json.decode(
                GoldenScene.self, from: Data(contentsOf: folder.appendingPathComponent("trace.json")))
            try XCTContextCompat.run(item.id) { try replay(scene, folder, s) }
            XCTAssertEqual(scene.text, item.python)
        }
    }

    private func replay(_ scene: GoldenScene, _ folder: URL, _ s: NaturalSceneSettings) throws {
        var passes: [[SceneRegion]] = []
        for (i, pass) in scene.passes.enumerated() {
            let canvas = SceneCanvas.region(width: scene.width, height: scene.height, size: pass.size)
            let boxes = SceneRegions.decode(
                try pass.tensor.load(folder), canvas: canvas,
                threshold: i == 0 ? s.stage1.confThr : s.stage1.fallbackConfThr, settings: s.stage1)
            checkRegions(boxes, pass.boxes)
            passes.append(boxes)
        }
        let first = try XCTUnwrap(passes.first)
        XCTAssertEqual(
            SceneRegions.needsFallback(first, height: scene.height, settings: s.stage1), passes.count == 2)
        let protected = SceneRegions.protect(
            first, fallback: passes.count == 2 ? passes[1] : [], settings: s.stage1)
        checkRegions(protected, scene.protected)
        let merged = SceneRegions.mergeFragments(protected, settings: s.stage1)
        checkRegions(merged, scene.merged)
        let completed = SceneRegions.completeParagraphs(merged, settings: s.stage1)
        checkRegions(completed, scene.completed)
        let boxes = completed.map {
            SceneRegions.pad($0, width: scene.width, height: scene.height, settings: s.stage1)
        }
        XCTAssertEqual(boxes.count, scene.crops.count)
        var groups: [[SceneCell]] = []
        for (box, crop) in zip(boxes, scene.crops) {
            XCTAssertEqual([box.x0, box.y0, box.x1, box.y1], crop.box)
            let f = try replayArm(.factorized, crop.factorized, box, folder, s)
            let h = try replayArm(.hybrid, crop.hybrid, box, folder, s)
            let fused = SceneCells.ensemble(factorized: f, hybrid: h, settings: s.stage2)
            checkCells(fused, crop.fused)
            groups.append(fused.map { $0.offset(x: Double(box.x0), y: Double(box.y0)) })
        }
        let result = NaturalTranscript.decodeScene(groups, settings: s)
        XCTAssertEqual(result.text, scene.text)
        // Python returns region traversal order, Swift returns transcript order for VoiceOver/overlay positions.
        checkCells(
            result.cells.sorted { ($0.cy, $0.cx) < ($1.cy, $1.cx) },
            scene.kept.sorted { ($0.y0 + $0.y1, $0.x0 + $0.x1) < ($1.y0 + $1.y1, $1.x0 + $1.x1) })
    }
    private func replayArm(
        _ arm: SceneArm, _ golden: GoldenArm, _ crop: SceneCrop, _ dir: URL,
        _ s: NaturalSceneSettings
    ) throws -> [SceneCell] {
        let tiles = SceneCells.tiles(width: crop.width, height: crop.height, arm: arm, settings: s.stage2)
        XCTAssertEqual(tiles.map { [$0.lowerBound, $0.upperBound] }, golden.windows.map(\.tile))
        var windows: [[SceneCell]] = []
        for (tile, window) in zip(tiles, golden.windows) {
            var views: [[SceneCell]] = []
            let canvas = SceneCanvas.window(width: tile.count, height: crop.height, arm: arm)
            XCTAssertEqual(window.tensors.count, 3)
            XCTAssertEqual(window.views.count, 3)
            for (i, tensor) in window.tensors.enumerated() {
                let cells = SceneCells.decodeView(
                    try tensor.load(dir), arm: arm, view: SceneView.allCases[i], canvas: canvas, settings: s.stage2)
                checkCells(cells, window.views[i])
                views.append(cells)
            }
            let fused = SceneCells.fuseViews(views, arm: arm, settings: s.stage2)
            checkCells(fused, window.fused)
            windows.append(fused)
        }
        let stitched = SceneCells.stitch(
            windows, tiles: tiles, width: crop.width, height: crop.height, settings: s.stage2)
        checkCells(stitched, golden.stitched)
        return stitched
    }
    private func checkRegions(
        _ values: [SceneRegion], _ golden: [GoldenRegion], file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertEqual(values.count, golden.count, file: file, line: line)
        for (a, b) in zip(values, golden) {
            for (x, y) in zip([a.x0, a.y0, a.x1, a.y1, a.score], [b.x0, b.y0, b.x1, b.y1, b.score]) {
                XCTAssertEqual(x, y, accuracy: 0.001, file: file, line: line)
            }
        }
    }
    private func checkCells(
        _ values: [SceneCell], _ golden: [GoldenCell], file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertEqual(values.count, golden.count, file: file, line: line)
        for (a, b) in zip(values, golden) {
            XCTAssertEqual(a.mask, b.mask, file: file, line: line)
            for (x, y) in zip([a.x0, a.y0, a.x1, a.y1, a.borderDist], [b.x0, b.y0, b.x1, b.y1, b.borderDist]) {
                XCTAssertEqual(x, y, accuracy: 0.001, file: file, line: line)
            }
            for (x, y) in zip(a.bitProbs + [a.score], b.bitProbs + [b.score]) {
                XCTAssertEqual(x, y, accuracy: 0.000002, file: file, line: line)
            }
        }
    }
}

// XCTContext is not available in corelibs-xctest.
private enum XCTContextCompat {
    static func run(_ name: String, _ body: () throws -> Void) throws {
        #if canImport(Darwin)
            try XCTContext.runActivity(named: name) { _ in try body() }
        #else
            try body()
        #endif
    }
}
