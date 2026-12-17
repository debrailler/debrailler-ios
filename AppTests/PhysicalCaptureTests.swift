#if !targetEnvironment(simulator)
import AVFoundation
import Combine
import UIKit
import XCTest
@testable import Debrailler

final class PhysicalCaptureTests: XCTestCase {
    /// Opt-in hardware check. Retain only timing and gate counts, never camera pixels.
    @MainActor
    func testGuidanceOnRearCameraAndAfterRestart() async throws {
        let marker = URL.documentsDirectory.appending(path: "phase5-live-camera")
        guard FileManager.default.fileExists(atPath: marker.path) else {
            throw XCTSkip("Install Documents/phase5-live-camera to exercise the physical camera.")
        }
        let device = try XCTUnwrap(AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back))
        let previousIdleTimer = UIApplication.shared.isIdleTimerDisabled
        UIApplication.shared.isIdleTimerDisabled = true
        defer { UIApplication.shared.isIdleTimerDisabled = previousIdleTimer }
        let camera = GuidedCamera()
        defer { camera.stop() }
        for pass in 1...2 {
            var times: [TimeInterval] = []
            var framed = 0, aligned = 0, ready = 0
            var lightStayedOff = true
            camera.start(mode: .unknown)
            let subscription = camera.$display.compactMap { $0 }.sink { frame in
                times.append(ProcessInfo.processInfo.systemUptime)
                if frame.checks.aligned { aligned += 1 }
                if frame.checks.framed { framed += 1 }
                if frame.checks.ready { ready += 1 }
                lightStayedOff = lightStayedOff && device.torchMode == .off && !device.isTorchActive
            }
            defer { subscription.cancel() }
            let deadline = ContinuousClock.now.advanced(by: .seconds(75))
            var requestedStill = false
            while camera.captured == nil && ContinuousClock.now < deadline {
                if times.count >= 30 && !requestedStill && camera.status == .live {
                    requestedStill = true
                    camera.captureStill()
                }
                switch camera.status {
                case .denied: throw XCTSkip("Camera permission was denied on the phone.")
                case .failed(let message): return XCTFail(message)
                default: break
                }
                try await Task.sleep(for: .milliseconds(100))
            }
            guard let photo = camera.captured, times.count >= 2,
                  let first = times.first, let last = times.last, last > first else {
                return XCTFail("Pass \(pass) ended with \(times.count) previews, camera \(camera.status), app state \(UIApplication.shared.applicationState.rawValue).")
            }
            XCTAssertGreaterThan(max(photo.width, photo.height), 768, "Delivered a preview instead of a capture")
            XCTAssertLessThanOrEqual(ready, aligned)
            XCTAssertLessThanOrEqual(aligned, framed)
            XCTAssertTrue(lightStayedOff, "The rear torch activated during live capture.")
            let fps = Double(times.count - 1) / (last - first)
            let report = "Pass \(pass), \(times.count) previews, \(fps) Hz, framed \(framed), aligned \(aligned), ready \(ready), manual shutter requested \(requestedStill), torch stayed off \(lightStayedOff)"
            let receipt = XCTAttachment(string: report)
            receipt.name = "Physical capture pass \(pass)"
            receipt.lifetime = .keepAlways
            add(receipt)
            print(report)
            camera.stop()
        }
    }
}
#endif
