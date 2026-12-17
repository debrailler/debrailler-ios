#if !targetEnvironment(simulator)
import CoreML
import Foundation
import NaturalSceneCore
import PageRectification
import XCTest
@testable import Debrailler

final class NaturalScenePlacementTests: XCTestCase {
    /// The staged sign fixtures opt the phone into the hardware checks. Instruments
    /// provides the independent execution evidence for the compiler placements here.
    func testPreferredConvolutionPlacementOnDevice() async throws {
        guard #available(iOS 17.4, *) else { throw XCTSkip("MLComputePlan requires iOS 17.4.") }
        guard FileManager.default.fileExists(atPath: URL.documentsDirectory
            .appending(path: "parity_fixtures/index.json").path) else {
            throw XCTSkip("Stage the natural-scene parity fixtures on the phone first.")
        }
        let models = try NaturalSceneSettings.load(json: Data(ReaderSettings.json().utf8)).models
        var modelReports: [Report] = []
        let resources = [(models.stage1Package, models.stage1CheckpointSha256),
                         (models.factorizedPackage, models.factorizedCheckpointSha256),
                         (models.hybridPackage, models.hybridCheckpointSha256)]
        for (resource, expectedHash) in resources {
            let config = MLModelConfiguration()
            config.computeUnits = CoreMLNaturalSceneRecognizer.defaultComputeUnits(forRegion: resource == models.stage1Package)
            let name = URL(fileURLWithPath: resource).deletingPathExtension().lastPathComponent
            let url = try XCTUnwrap(Bundle.main.url(forResource: name, withExtension: "mlmodelc", subdirectory: "Models"))
            let hash = try autoreleasepool {
                let model = try MLModel(contentsOf: url, configuration: config)
                let metadata = model.modelDescription.metadata[.creatorDefinedKey] as? [String: String]
                return try XCTUnwrap(metadata?["debrailler.checkpoint.sha256"])
            }
            XCTAssertEqual(hash, expectedHash)
            let plan = try await MLComputePlan.load(contentsOf: url, configuration: config)
            guard case .program(let program) = plan.modelStructure else {
                return XCTFail("Expected an mlprogram in \(name).")
            }
            var report = Report(model: name, checkpointSHA256: hash)
            for function in program.functions.values {
                collect(block: function.block, plan: plan, report: &report)
            }
            XCTAssertGreaterThan(report.total, 0, "No convolutions found in \(name).")
            modelReports.append(report)
        }
        let attachment = XCTAttachment(data: try JSONEncoder().encode(modelReports), uniformTypeIdentifier: "public.json")
        attachment.name = "Core ML compiler preferred convolution placement"
        attachment.lifetime = .keepAlways
        add(attachment)
        let total = modelReports.reduce(0) { $0 + $1.total }
        let ane = modelReports.reduce(0) { $0 + $1.neuralEngine }
        print("Core ML compiler prefers ANE for \(ane)/\(total) convolutions: \(modelReports)")
        XCTAssertGreaterThan(2 * ane, total, "The compiler should place a majority of convolutions on ANE.")
    }

    private struct Report: Encodable {
        let model, checkpointSHA256: String
        var neuralEngine = 0, cpu = 0, gpu = 0, unspecified = 0
        var total: Int { neuralEngine + cpu + gpu + unspecified }
    }

    @available(iOS 17.4, *)
    private func collect(block: MLModelStructure.Program.Block, plan: MLComputePlan, report: inout Report) {
        for operation in block.operations {
            // MLComputePlan returns version-qualified MIL names such as "ios17.conv".
            if operation.operatorName.split(separator: ".").last == "conv" {
                switch plan.deviceUsage(for: operation)?.preferred {
                case .neuralEngine?: report.neuralEngine += 1
                case .cpu?: report.cpu += 1
                case .gpu?: report.gpu += 1
                default: report.unspecified += 1
                }
            }
            for nested in operation.blocks { collect(block: nested, plan: plan, report: &report) }
        }
    }
}
#endif
