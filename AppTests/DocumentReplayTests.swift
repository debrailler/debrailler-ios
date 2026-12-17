#if os(iOS) || os(macOS)
import CBraille
import CoreML
import CryptoKit
import Foundation
import PageRectification
#if os(iOS)
import UIKit
import XCTest
@testable import Debrailler

final class DocumentReplayTests: XCTestCase {
    #if targetEnvironment(simulator)
    func testDocumentReplay() async throws {
        guard let run = ProcessInfo.processInfo.environment["DEBRAILLER_DOC_V5"] else {
            throw XCTSkip("Set TEST_RUNNER_DEBRAILLER_DOC_V5 to a prepared private run directory.")
        }
        try await DocumentReplay.run(URL(filePath: run))
    }
    #else
    @MainActor
    func testPublicPagePreparation() async throws {
        guard ProcessInfo.processInfo.environment["DEBRAILLER_PUBLIC_PAGES"] == "1" else {
            throw XCTSkip("Stage the public originals in Library/Caches/doc-v5-public first.")
        }
        let root = URL.cachesDirectory.appending(path: "doc-v5-public")
        let idle = UIApplication.shared.isIdleTimerDisabled
        UIApplication.shared.isIdleTimerDisabled = true
        defer { UIApplication.shared.isIdleTimerDisabled = idle }
        try await DocumentReplay.run(root, publicOriginals: true)
        var info = task_vm_info_data_t()
        let capacity = MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.stride
        var count = mach_msg_type_number_t(capacity)
        let status = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: capacity) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        if status == KERN_SUCCESS {
            print("Document replay peak physical footprint in bytes \(info.ledger_phys_footprint_peak)")
        }
        if #available(iOS 17.4, *) {
            try await reportPlacement()
        }
    }

    /// The compiler's preferred device is separate from runtime dispatch.
    @available(iOS 17.4, *)
    private func reportPlacement() async throws {
        let config = MLModelConfiguration()
        config.computeUnits = .cpuAndNeuralEngine
        let url = try XCTUnwrap(Bundle.main.url(forResource: "Hybrid", withExtension: "mlmodelc",
                                                subdirectory: "Models"))
        let plan = try await MLComputePlan.load(contentsOf: url, configuration: config)
        guard case .program(let program) = plan.modelStructure else {
            return XCTFail("Expected a Core ML program")
        }
        var total = 0, ane = 0
        func collect(_ block: MLModelStructure.Program.Block) {
            for op in block.operations {
                if op.operatorName.split(separator: ".").last == "conv" {
                    total += 1
                    if case .neuralEngine? = plan.deviceUsage(for: op)?.preferred { ane += 1 }
                }
                for child in op.blocks { collect(child) }
            }
        }
        for function in program.functions.values { collect(function.block) }
        XCTAssertGreaterThan(total, 0)
        print("Document compiler prefers ANE for \(ane)/\(total) convolutions")
    }

    // Only the matching staged test cache can be removed, after the host has copied its results.
    func testRemovePublicReplayCache() throws {
        guard let expected = ProcessInfo.processInfo.environment["DEBRAILLER_REMOVE_PUBLIC_JOBS_SHA256"] else {
            throw XCTSkip("Set the staged jobs digest after collecting the public replay.")
        }
        let root = URL.cachesDirectory.appending(path: "doc-v5-public")
        let data = try Data(contentsOf: root.appending(path: "jobs.json"))
        guard DocumentReplay.hash(data) == expected else { throw RecognitionError.invalidImage }
        try FileManager.default.removeItem(at: root)
    }
    #endif
}
#else
// The command-line host links the same recognizer without the UIKit settings screen.
enum AppLocale {
    static func string(_ value: String) -> String { value }
}
@main
enum ReplayMain {
    static func main() async throws {
        let folder = URL(filePath: CommandLine.arguments[1])
        if CommandLine.arguments.contains("--inspect-crops") {
            try await DocumentReplay.inspectCrops(folder)
        } else {
            try await DocumentReplay.run(folder)
        }
    }
}
#endif

/// The simulator and macOS host consume the same numbered, local-only jobs.
/// No reference text, page identities or private images go into XCTest attachments.
private enum DocumentReplay {
    struct Job: Decodable {
        let number: Int
        let imageHash, rgbaHash: String
        let sheet, negative, repeatRead: Bool
        let manual: [[Double]]?
    }

    struct Output: Codable {
        let width, height: Int
        let lines: [String]
        let cells: [BrailleCell]
        let dots: [BrailleDot]
        let corners: [[Double]]?
        let quarterTurns: Int?
        let orientationRetried: Bool?
    }

    static func hash(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    #if os(macOS)
    /// Reuse the saved Vision corners. Vary only the sheet prior on the exact
    /// same corrected pixels. Separately change the renderer with the prior on.
    /// These outputs are in page coordinates.
    static func inspectCrops(_ folder: URL) async throws {
        let jobs = try JSONDecoder().decode([Job].self, from: Data(contentsOf: folder.appending(path: "jobs.json")))
        let settings = try ReaderSettings.json()
        guard hash(Data(settings.utf8)) == (try String(contentsOf: folder.appending(path: "settings.sha256"),
                                                        encoding: .utf8)) else { throw RecognitionError.invalidModel }
        let reader = CoreMLHybridRecognizer()
        let rectifier = PageRectifier()
        for job in jobs {
            let name = String(format: "%03d", job.number)
            let output = folder.appending(path: name)
            let original = try JSONDecoder().decode(Output.self, from: Data(contentsOf: output.appending(path: "automatic.json")))
            guard let points = original.corners else { continue }
            let input = folder.deletingLastPathComponent().appending(path: "fixtures/\(name)/original")
            let data = try Data(contentsOf: input)
            guard hash(data) == job.imageHash, points.allSatisfy({ $0.count == 2 }),
                  let corners = PageCorners(points.map { CGPoint(x: $0[0], y: $0[1]) }) else {
                throw RecognitionError.invalidImage
            }
            let image = try InputAdapter.orientedImage(from: data)
            let page = try rectifier.prepare(image, orientation: .up, selection: .reviewed(corners))
            guard page.rectified, page.supportsSheetWidth else { throw RecognitionError.invalidImage }
            let w = page.image.width, h = page.image.height
            let pixels = try InputAdapter.rgba(page.image, width: w, height: h)
            for prior in [true, false] {
                let raw = try await reader.nativePage(pixels, width: w, height: h, single: false,
                                                      sheet: prior, settings: settings)
                let file = prior ? "prior.json" : "no-prior.json"
                try raw.write(to: output.appending(path: file), options: .atomic)
            }
            let rgba = try InputAdapter.rgba(image, width: image.width, height: image.height)
            // Retain the native branch flags that the UI result intentionally drops.
            let source = try await reader.nativePage(rgba, width: image.width, height: image.height,
                                                     single: false, sheet: false, settings: settings)
            try source.write(to: output.appending(path: "source-native.json"), options: .atomic)
            var cubic = [UInt8](repeating: 0, count: w * h * 4)
            guard db_test_warp(rgba, Int32(image.width), Int32(image.height), points.flatMap({ $0 }),
                               &cubic, Int32(w), Int32(h)) == 0 else { throw RecognitionError.invalidImage }
            let result = try await reader.nativePage(cubic, width: w, height: h, single: false,
                                                     sheet: true, settings: settings)
            try result.write(to: output.appending(path: "cubic.json"), options: .atomic)
            print("Checked crop \(name)")
            fflush(stdout)
        }
    }
    #endif

    static func run(_ folder: URL, publicOriginals: Bool = false) async throws {
        let jobs = try JSONDecoder().decode([Job].self, from: Data(contentsOf: folder.appending(path: "jobs.json")))
        let fixtures = publicOriginals ? folder : folder.deletingLastPathComponent().appending(path: "fixtures")
        let destination = publicOriginals ? folder.appending(path: "reads") : folder
        if publicOriginals {
            guard jobs.map(\.number) == Array(0..<87) + Array(129..<133) else {
                throw RecognitionError.invalidImage
            }
        }
        let settings = try ReaderSettings.json()
        guard !jobs.isEmpty, hash(Data(settings.utf8)) == (try String(
            contentsOf: folder.appending(path: "settings.sha256"), encoding: .utf8)) else {
            throw RecognitionError.invalidModel
        }
        let shared = CoreMLHybridRecognizer()
        for job in jobs {
            let name = String(format: "%03d", job.number)
            let input = fixtures.appending(path: name)
            let output = destination.appending(path: name)
            try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
            let image = try autoreleasepool {
                let data = try Data(contentsOf: input.appending(path: "original"))
                guard hash(data) == job.imageHash else { throw RecognitionError.invalidImage }
                return try InputAdapter.orientedImage(from: data)
            }
            let reader = job.repeatRead ? CoreMLHybridRecognizer() : shared
            let start = ContinuousClock.now
            let detected = await reader.detectCorners(in: image)
            func read(_ label: String, _ corners: PageCorners?, _ mode: PageSideMode) async throws -> String {
                // Same selection the app passes after review, including a full-image fallback.
                let result = try await reader.recognize(image: image, mode: mode, selection: .reviewed(corners)) { _ in }
                guard result.width == image.width, result.height == image.height else {
                    throw RecognitionError.invalidResult
                }
                let record = Output(width: result.width, height: result.height,
                                    lines: result.text.split(separator: "\n").map(String.init),
                                    cells: result.cells, dots: result.dots,
                                    corners: corners?.points.map { [$0.x, $0.y] },
                                    quarterTurns: result.quarterTurns, orientationRetried: result.orientationRetried)
                try JSONEncoder().encode(record).write(to: output.appending(path: label + ".json"), options: .atomic)
                return result.text
            }
            let first = try await read("automatic", detected, .unknown)
            if publicOriginals {
                print("Document automatic \(name) including Vision and JSON write \(start.duration(to: .now))")
            }
            if job.repeatRead {
                let repeated = try await read("warm", detected, .unknown)
                guard first == repeated else { throw RecognitionError.invalidResult }
            }
            if let manual = job.manual {
                guard manual.allSatisfy({ $0.count == 2 }),
                      let corners = PageCorners(manual.map { CGPoint(x: $0[0], y: $0[1]) }) else {
                    throw RecognitionError.invalidImage
                }
                _ = try await read("manual", corners, .unknown)
            }
            if job.negative { _ = try await read("single", detected, .single) }
            #if !targetEnvironment(simulator)
            // Hold the ImageIO raster fixed and remove only the Vision-selected crop.
            if detected != nil { _ = try await read("uncropped", nil, .unknown) }
            #endif
            if publicOriginals {
                if job.negative { _ = try await read("uncropped-single", nil, .single) }
            } else {
                try await reader.frozenPixels(input: input, output: output, job: job, settings: settings)
            }
            print("Document replay finished \(name)")
            fflush(stdout)
        }
    }
}

private extension CoreMLHybridRecognizer {
    /// Bypass only ImageIO's original-file decode and Vision. Require byte-for-byte
    /// agreement with the desktop projection before calling the native tile bridge.
    func frozenPixels(input: URL, output: URL, job: DocumentReplay.Job, settings: String) throws {
        try autoreleasepool {
            let image = try InputAdapter.orientedImage(from: Data(contentsOf: input.appending(path: "page.png")))
            let rgba = try InputAdapter.rgba(image, width: image.width, height: image.height)
            guard DocumentReplay.hash(Data(rgba)) == job.rgbaHash else { throw RecognitionError.invalidImage }
            for single in job.negative ? [false, true] : [false] {
                let raw = try nativePage(rgba, width: image.width, height: image.height, single: single,
                                         sheet: job.sheet, settings: settings)
                let file = single ? "fixed-single.json" : "fixed.json"
                try raw.write(to: output.appending(path: file), options: .atomic)
            }
        }
    }

    func nativePage(_ pixels: [UInt8], width: Int, height: Int, single: Bool, sheet: Bool,
                    settings: String) throws -> Data {
        let provider = try makeTileProvider()
        let bridge = PrintedReaderBridge(predict: provider.predict, progress: { _ in })
        let response = bridge.read(pixels: pixels, width: Int32(width), height: Int32(height),
                                   side: Int32(single ? DB_SIDE_SINGLE : DB_SIDE_UNKNOWN),
                                   fullSheet: sheet, settings: settings)
        defer { db_printed_text_free(response.text) }
        if let error = provider.error { throw error }
        guard response.status == DB_OK, let text = response.text else { throw RecognitionError.invalidResult }
        return Data(bytes: text, count: strlen(text))
    }
}
#endif
