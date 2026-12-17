#if DEBRAILLER_INSTRUMENTS
import Darwin
import Foundation
import os

/// Run once in a fresh app process. The signposts and clock cover the same production
/// recognition call. Photo import, report I/O, and the attach delay are outside it.
actor NaturalSceneProfile {
    static let shared = NaturalSceneProfile()
    static let argument = "--profile-staged-signs"

    private let log = Logger(subsystem: "org.debrailler.research", category: "sign-profile")
    private let signposter = OSSignposter(logHandle: OSLog(subsystem: "org.debrailler.research", category: .pointsOfInterest))
    private var started = false

    private struct Sample: Encodable {
        let fixture, thermalBefore, thermalAfter: String
        let processCold: Bool
        let pass, width, height, cells: Int
        let recognitionSeconds: Double
        let physicalFootprintBytes, processPeakPhysicalFootprintBytes: UInt64?
    }

    private struct Report: Encodable {
        var status = "running"
        let startedAt = Date()
        let osVersion = ProcessInfo.processInfo.operatingSystemVersionString
        var samples: [Sample] = []
        var error: String?

        func save() throws {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(self).write(to: URL.documentsDirectory.appending(path: "step3b-profile.json"),
                                           options: .atomic)
        }
    }

    func run() async {
        guard !started else { return }
        started = true
        var report = Report()
        do {
            try report.save()
            try await Task.sleep(for: .seconds(3))
            let reader = CoreMLNaturalSceneRecognizer()
            let fixtures = URL.documentsDirectory.appending(path: "parity_fixtures")
            for (id, passes) in [("01", 4), ("04", 3), ("08", 3), ("07", 1)] {
                let file = fixtures.appending(path: id).appending(path: "image.png")
                let image = try autoreleasepool { try InputAdapter.orientedImage(from: Data(contentsOf: file)) }
                for pass in 1...passes {
                    try Task.checkCancellation()
                    let before = thermalState
                    let interval = signposter.beginInterval("Recognize sign", id: signposter.makeSignpostID(),
                                                           "fixture \(id, privacy: .public), pass \(pass)")
                    let start = ContinuousClock.now
                    let result: BrailleResult
                    let elapsed: Duration
                    do {
                        defer { signposter.endInterval("Recognize sign", interval) }
                        result = try await reader.recognize(image: image, mode: .unknown) { _ in }
                        elapsed = start.duration(to: .now)
                    }
                    let memory = footprint()
                    let parts = elapsed.components
                    let seconds = Double(parts.seconds) + Double(parts.attoseconds) / 1e18
                    report.samples.append(Sample(fixture: id, thermalBefore: before, thermalAfter: thermalState,
                                                 processCold: report.samples.isEmpty, pass: pass, width: image.width,
                                                 height: image.height, cells: result.cells.count, recognitionSeconds: seconds,
                                                 physicalFootprintBytes: memory?.current, processPeakPhysicalFootprintBytes: memory?.peak))
                    try report.save()
                }
            }
            report.status = "complete"
        } catch {
            report.status = "failed"
            report.error = error.localizedDescription
            log.error("Sign profiling failed: \(error.localizedDescription, privacy: .public)")
        }
        do { try report.save() }
        catch { log.error("Could not save sign profile: \(error.localizedDescription, privacy: .public)") }
    }

    private var thermalState: String {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: "nominal"
        case .fair: "fair"
        case .serious: "serious"
        case .critical: "critical"
        @unknown default: "unknown"
        }
    }

    private func footprint() -> (current: UInt64, peak: UInt64)? {
        var info = task_vm_info_data_t()
        let capacity = MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.stride
        var count = mach_msg_type_number_t(capacity)
        let status = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: capacity) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard status == KERN_SUCCESS, info.ledger_phys_footprint_peak > 0 else { return nil }
        return (info.phys_footprint, UInt64(info.ledger_phys_footprint_peak))
    }
}
#endif
