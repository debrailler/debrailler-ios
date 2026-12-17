#if !targetEnvironment(simulator)
import CoreML
import Darwin
import Foundation
import NaturalSceneCore
import PageRectification
import XCTest
@testable import Debrailler

/// Stage two only. Documents/profiling-batch3 contains the two optional compiled batch-three exports.
/// Timing starts after both the view preparation and the first model prediction; it covers three views.
final class NaturalSceneBatchTests: XCTestCase {
    private struct Result {
        let tensors: [SceneTensor]
        let medianMS, p90MS: Double
        let baselineMiB, sampledPeakMiB: Double
    }

    func testStage2BatchSizesOnDevice() throws {
        let documents = URL.documentsDirectory
        let alternatives = documents.appending(path: "profiling-batch3")
        guard FileManager.default.fileExists(atPath: alternatives.path) else {
            throw XCTSkip("Copy both compiled profiling models to Documents/profiling-batch3.")
        }
        let source = documents.appending(path: "parity_fixtures/01/image.png")
        let image = try NaturalSceneImage(InputAdapter.orientedImage(from: Data(contentsOf: source)))
        // First padded crop in frozen fixture 01. It uses exactly one window in each arm.
        let crop = SceneCrop(x0: 1, y0: 240, x1: 483, y1: 334)
        let settings = try NaturalSceneSettings.load(json: Data(ReaderSettings.json().utf8))
        let bundled = try XCTUnwrap(Bundle.main.resourceURL).appending(path: "Models")
        var notes = ["Fixture 01, three views per pass, batch-one then batch-three. Memory is process physical footprint sampled after predictions."]
        for arm in SceneArm.allCases {
            let factorized = arm == .factorized
            let key = factorized ? "NaturalStage2Factorized" : "NaturalStage2Hybrid"
            let expectedHash = factorized ? settings.models.factorizedCheckpointSha256 : settings.models.hybridCheckpointSha256
            let canvas = SceneCanvas.window(width: crop.width, height: crop.height, arm: arm)
            XCTAssertEqual(SceneCells.tiles(width: crop.width, height: crop.height, arm: arm, settings: settings.stage2), [0..<crop.width])
            let views = try SceneView.allCases.map { try image.tensor(crop: crop, canvas: canvas, view: $0, arm: arm) }
            let singleShape = factorized ? [1, 11, 3360] : [1, 9, 40, 128]
            let one = try autoreleasepool {
                try benchmark(url: bundled.appending(path: key + ".mlmodelc"), views: views, batch: 1,
                              singleShape: singleShape, expectedHash: expectedHash)
            }
            let three = try autoreleasepool {
                try benchmark(url: alternatives.appending(path: key + ".mlmodelc"), views: views, batch: 3,
                              singleShape: singleShape, expectedHash: expectedHash)
            }
            func masks(_ tensors: [SceneTensor]) -> [Int] {
                let detections = zip(tensors, SceneView.allCases).map {
                    SceneCells.decodeView($0.0, arm: arm, view: $0.1, canvas: canvas, settings: settings.stage2)
                }
                return SceneCells.fuseViews(detections, arm: arm, settings: settings.stage2)
                    .sorted { $0.cx < $1.cx }.map(\.mask)
            }
            let singleMasks = masks(one.tensors), batchedMasks = masks(three.tensors)
            let scoreChannel = factorized ? 4 : 2
            let maxScoreDelta: Float = zip(one.tensors, three.tensors).map { sequential, batched in
                let indices = (scoreChannel * sequential.anchors)..<((scoreChannel + 1) * sequential.anchors)
                return indices.reduce(Float.zero) { max($0, abs(sequential.values[$1] - batched.values[$1])) }
            }.max() ?? 0
            notes += ["\(key) per 3 views, median/p90 ms: sequential \(one.medianMS)/\(one.p90MS), batch \(three.medianMS)/\(three.p90MS)",
                      "Footprint baseline → sampled peak MiB: sequential \(one.baselineMiB) → \(one.sampledPeakMiB), batch \(three.baselineMiB) → \(three.sampledPeakMiB)",
                      "Maximum objectness/center-score difference \(maxScoreDelta); fused dot masks sequential \(singleMasks), batch \(batchedMasks)"]
            XCTAssertFalse(singleMasks.isEmpty, "\(key) did not detect the known strip.")
            XCTAssertEqual(singleMasks, batchedMasks, "\(key) batch-three changed the fused reading on fixture 01.")
        }
        let text = notes.joined(separator: "\n")
        let receipt = XCTAttachment(string: text)
        receipt.name = "Stage 2 batch comparison"
        receipt.lifetime = .keepAlways
        add(receipt)
        print(text)
    }

    private func benchmark(url: URL, views: [MLMultiArray], batch: Int, singleShape: [Int],
                           expectedHash: String) throws -> Result {
        let baseline = try footprintMiB()
        let config = MLModelConfiguration()
        config.computeUnits = .cpuAndNeuralEngine
        let model = try MLModel(contentsOf: url, configuration: config)
        let metadata = model.modelDescription.metadata[.creatorDefinedKey] as? [String: String]
        XCTAssertEqual(metadata?["debrailler.checkpoint.sha256"], expectedHash)
        let inputs = batch == 1 ? views : [MLMultiArray(concatenating: views, axis: 0, dataType: .float32)]
        let providers = try inputs.map { try MLDictionaryFeatureProvider(dictionary: ["rgb": MLFeatureValue(multiArray: $0)]) }
        let shape = [batch] + singleShape.dropFirst()
        func predict(_ provider: MLFeatureProvider) throws -> MLMultiArray {
            let result = try model.prediction(from: provider)
            let output = try XCTUnwrap(result.featureValue(for: "predictions")?.multiArrayValue)
            guard output.dataType == .float32, output.shape.map(\.intValue) == shape else {
                throw RecognitionError.invalidResult
            }
            return output
        }
        var times: [Double] = []
        var peak = try footprintMiB()
        for pass in 0...9 {
            var elapsed: UInt64 = 0
            for provider in providers {
                try autoreleasepool {
                    let start = DispatchTime.now().uptimeNanoseconds
                    let output = try predict(provider)
                    elapsed += DispatchTime.now().uptimeNanoseconds - start
                    // Sample while the output is alive; exclude sampling overhead from inference time.
                    peak = max(peak, try withExtendedLifetime(output) { try footprintMiB() })
                }
            }
            if pass != 0 { times.append(Double(elapsed) / 1e6) }
        }
        // Capture separate outputs after timing. MLShapedArray honors non-contiguous strides.
        let channels = singleShape[1], anchors = singleShape.dropFirst(2).reduce(1, *)
        let size = channels * anchors
        var tensors: [SceneTensor] = []
        for provider in providers {
            let values = MLShapedArray<Float32>(try predict(provider)).scalars
            for i in 0..<batch {
                let slice = values[(i * size)..<((i + 1) * size)]
                guard slice.allSatisfy(\.isFinite) else { throw RecognitionError.invalidResult }
                tensors.append(try SceneTensor(channels: channels, anchors: anchors, values: Array(slice)))
            }
        }
        times.sort()
        return Result(tensors: tensors, medianMS: times[4], p90MS: times[8],
                      baselineMiB: baseline, sampledPeakMiB: peak)
    }

    private func footprintMiB() throws -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.size)
        let capacity = Int(count)
        let status = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: capacity) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard status == KERN_SUCCESS else { throw NSError(domain: NSMachErrorDomain, code: Int(status)) }
        return Double(info.phys_footprint) / 1_048_576
    }
}
#endif
