import AVFoundation
import Combine
import CoreImage
import Vision

enum CameraLightPolicy {
    static let torch: AVCaptureDevice.TorchMode = .off
    static let flash: AVCaptureDevice.FlashMode = .off

    static func apply(to device: AVCaptureDevice) throws {
        guard device.hasTorch else { return }
        try device.lockForConfiguration()
        defer { device.unlockForConfiguration() }
        guard device.isTorchModeSupported(torch) else {
            throw CameraFailure(AppLocale.string("The camera light cannot be switched off."))
        }
        device.torchMode = torch
    }

    static func photoSettings() -> AVCapturePhotoSettings {
        let settings = AVCapturePhotoSettings()
        settings.flashMode = flash
        return settings
    }
}

private struct CameraFailure: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

enum CameraStatus: Equatable {
    case starting, live, denied, interrupted, failed(String)
}

struct CameraDisplay {
    let preview: CGImage
    let quad: CaptureQuad?
    let checks: CaptureChecks
}

/// All session configuration, frame analysis, photo callbacks and selection run on one queue.
/// Published state and the presentation token belong to the main queue.
final class GuidedCamera: NSObject, ObservableObject, AVCaptureVideoDataOutputSampleBufferDelegate,
                          AVCapturePhotoCaptureDelegate {
    @Published private(set) var status = CameraStatus.starting
    @Published private(set) var display: CameraDisplay?
    @Published private(set) var captured: CGImage?

    private let queue = DispatchQueue(label: "Debrailler.guided-camera", qos: .userInitiated)
    private let context = CIContext(options: [.cacheIntermediates: false])
    private let document = VNDetectDocumentSegmentationRequest()
    private let rectangles: VNDetectRectanglesRequest = {
        let request = VNDetectRectanglesRequest()
        request.maximumObservations = 4
        request.minimumAspectRatio = 0.4
        request.minimumSize = 0.25
        request.quadratureTolerance = 20
        return request
    }()
    private var presented: UUID?

    // Queue-confined state below.
    private var runID: UUID?
    private var session: AVCaptureSession?
    private var device: AVCaptureDevice?
    private var photoOutput: AVCapturePhotoOutput?
    private var observers: [NSObjectProtocol] = []
    private var photoID: Int64?
    private var delivered = false
    private var subject = ScanSubject.document
    private var requiresTopLight = true
    private var lastSample = -Double.infinity
    private var currentQuad: CaptureQuad?
    private var alignment = AlignmentStability()
    private var focus = FocusStability()
    private var window = BestFrameWindow<CVPixelBuffer>()

    private static var rearCamera: AVCaptureDevice? {
        AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
    }
    private var missingCamera: String {
        AppLocale.string(subject == .sign ? "A rear camera is unavailable. You can choose a photo from Photos." :
                          "A rear camera is unavailable. You can choose a page from Photos.")
    }

    func start(mode: PageSideMode, subject: ScanSubject = .document) {
        dispatchPrecondition(condition: .onQueue(.main))
        let id = UUID()
        presented = id
        status = .starting
        display = nil
        captured = nil
        queue.async {
            self.teardown()
            self.runID = id
            self.subject = subject
            self.requiresTopLight = mode != .single
            switch AVCaptureDevice.authorizationStatus(for: .video) {
            case .authorized: self.startAuthorized(id)
            case .notDetermined:
                guard Self.rearCamera != nil else { self.fail(self.missingCamera); return }
                AVCaptureDevice.requestAccess(for: .video) { granted in
                    self.queue.async {
                        guard self.runID == id else { return }
                        if granted { self.startAuthorized(id) }
                        else { self.publish { $0.status = .denied } }
                    }
                }
            default: self.publish { $0.status = .denied }
            }
        }
    }

    func stop() {
        dispatchPrecondition(condition: .onQueue(.main))
        presented = nil
        queue.async { self.teardown() }
    }

    private func publish(_ apply: @escaping (GuidedCamera) -> Void) {
        guard let id = runID else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.presented == id else { return }
            apply(self)
        }
    }

    private func resetEvidence() {
        window.reset()
        alignment = AlignmentStability()
        focus = FocusStability()
        currentQuad = nil
        lastSample = -.infinity
    }

    private func teardown() {
        runID = nil
        observers.forEach(NotificationCenter.default.removeObserver)
        observers.removeAll()
        session?.stopRunning()
        session = nil
        device = nil
        photoOutput = nil
        photoID = nil
        delivered = false
        resetEvidence()
    }

    private func endCapture() {
        delivered = true
        photoID = nil
        resetEvidence()
        // Release a delegate's current sample before stopping its producer.
        let finishedSession = session
        queue.async { finishedSession?.stopRunning() }
    }

    private func fail(_ message: String) {
        endCapture()
        publish {
            $0.display = nil
            $0.status = .failed(message)
        }
    }

    private func startAuthorized(_ id: UUID) {
        guard runID == id else { return }
        do {
            guard let camera = Self.rearCamera else { throw CameraFailure(missingCamera) }
            let session = AVCaptureSession()
            let photos = AVCapturePhotoOutput()
            let video = AVCaptureVideoDataOutput()
            let input = try AVCaptureDeviceInput(device: camera)
            try CameraLightPolicy.apply(to: camera)
            session.beginConfiguration()
            do {
                guard session.canAddInput(input) else { throw CameraFailure(AppLocale.string("The rear camera is busy.")) }
                session.addInput(input)
                session.sessionPreset = session.canSetSessionPreset(.hd4K3840x2160) ? .hd4K3840x2160 : .high
                guard session.canAddOutput(video) else { throw CameraFailure(AppLocale.string("Live frames are unavailable.")) }
                session.addOutput(video)
                guard session.canAddOutput(photos) else { throw CameraFailure(AppLocale.string("Still capture is unavailable.")) }
                session.addOutput(photos)
                let lumaFormat = kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
                guard video.availableVideoPixelFormatTypes.contains(lumaFormat) else {
                    throw CameraFailure(AppLocale.string("The camera does not support the required image format."))
                }
                video.automaticallyConfiguresOutputBufferDimensions = false
                video.deliversPreviewSizedOutputBuffers = false
                video.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: lumaFormat]
                video.alwaysDiscardsLateVideoFrames = true
                video.setSampleBufferDelegate(self, queue: queue)
                // The app's interface holds portrait orientation. Video pixels and still EXIF
                // describe the same reading direction, including when the phone lies flat.
                for output in [video as AVCaptureOutput, photos as AVCaptureOutput] {
                    guard let connection = output.connection(with: .video),
                          connection.isVideoRotationAngleSupported(90) else {
                        throw CameraFailure(AppLocale.string("Portrait capture is unavailable."))
                    }
                    connection.videoRotationAngle = 90
                }
                try camera.lockForConfiguration()
                if subject == .sign, camera.isFocusPointOfInterestSupported {
                    camera.focusPointOfInterest = CGPoint(x: 0.5, y: 0.5)
                }
                if camera.isFocusModeSupported(.continuousAutoFocus) { camera.focusMode = .continuousAutoFocus }
                camera.unlockForConfiguration()
                try CameraLightPolicy.apply(to: camera)
                session.commitConfiguration()
            } catch {
                session.commitConfiguration()
                throw error
            }
            self.session = session
            device = camera
            photoOutput = photos
            observeSession(session)
            try resume()
        } catch { fail(error.localizedDescription) }
    }

    private func resume() throws {
        guard let session, let device, let photoOutput, !delivered else { return }
        photoID = nil
        resetEvidence()
        try CameraLightPolicy.apply(to: device)
        photoOutput.setPreparedPhotoSettingsArray([CameraLightPolicy.photoSettings()], completionHandler: nil)
        if !session.isRunning { session.startRunning() }
        guard session.isRunning else { throw CameraFailure(AppLocale.string("The camera could not start. Try opening it again.")) }
        try CameraLightPolicy.apply(to: device)
        publish { $0.status = .live }
    }

    private func observeSession(_ session: AVCaptureSession) {
        let center = NotificationCenter.default
        for name in [AVCaptureSession.wasInterruptedNotification, AVCaptureSession.interruptionEndedNotification,
                     AVCaptureSession.runtimeErrorNotification] {
            observers.append(center.addObserver(forName: name, object: session, queue: nil) { [weak self, weak session] note in
                let error = note.userInfo?[AVCaptureSessionErrorKey] as? AVError
                self?.queue.async { [weak self, weak session] in
                    guard let self, let session, session === self.session, !self.delivered else { return }
                    if name == AVCaptureSession.wasInterruptedNotification {
                        self.photoID = nil
                        self.resetEvidence()
                        self.publish { $0.display = nil; $0.status = .interrupted }
                    } else if name == AVCaptureSession.interruptionEndedNotification || error?.code == .mediaServicesWereReset {
                        do { try self.resume() } catch { self.fail(error.localizedDescription) }
                    } else { self.fail(error?.localizedDescription ?? AppLocale.string("The camera stopped unexpectedly.")) }
                }
            })
        }
    }

    func captureStill() {
        dispatchPrecondition(condition: .onQueue(.main))
        guard let id = presented, status == .live else { return }
        queue.async {
            // The checks govern automatic capture only. Claim the still on
            // the frame queue so a racing automatic capture can deliver at most once.
            guard self.runID == id, !self.delivered, self.photoID == nil,
                  let camera = self.device, let photos = self.photoOutput,
                  let session = self.session, session.isRunning, !session.isInterrupted else { return }
            do {
                try CameraLightPolicy.apply(to: camera)
                let settings = CameraLightPolicy.photoSettings()
                self.photoID = settings.uniqueID
                self.window.reset()
                photos.capturePhoto(with: settings, delegate: self)
            } catch { self.fail(error.localizedDescription) }
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        queue.async {
            guard output === self.photoOutput, self.photoID == photo.resolvedSettings.uniqueID else { return }
            do {
                if let error { throw error }
                guard let data = photo.fileDataRepresentation() else { throw CameraFailure(AppLocale.string("Could not read the photo.")) }
                self.deliver(try InputAdapter.orientedImage(from: data))
            } catch { self.fail(error.localizedDescription) }
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishCaptureFor settings: AVCaptureResolvedPhotoSettings,
                     error: Error?) {
        guard let error else { return }
        queue.async {
            guard output === self.photoOutput, self.photoID == settings.uniqueID, !self.delivered else { return }
            self.fail(error.localizedDescription)
        }
    }

    private func deliver(_ image: CGImage) {
        guard !delivered else { return }
        endCapture()
        publish { $0.captured = image }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        let time = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds
        guard !delivered, photoID == nil, session?.outputs.contains(where: { $0 === output }) == true,
              session?.isInterrupted == false, let camera = device, let pixels = CMSampleBufferGetImageBuffer(sampleBuffer),
              time.isFinite, time - lastSample >= 1.0 / 13 else { return }
        if time - lastSample > 0.30 { resetEvidence() }
        lastSample = time

        let image = CIImage(cvPixelBuffer: pixels)
        let scale = min(1, 768 / max(image.extent.width, image.extent.height))
        let small = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        guard let preview = context.createCGImage(small, from: small.extent) else {
            fail(AppLocale.string("The camera preview could not be displayed."))
            return
        }
        if subject == .sign {
            var variance = 0.0
            if CVPixelBufferLockBaseAddress(pixels, .readOnly) == kCVReturnSuccess {
                if let base = CVPixelBufferGetBaseAddressOfPlane(pixels, 0) {
                    variance = signFocusVariance(luma: base.assumingMemoryBound(to: UInt8.self),
                        width: CVPixelBufferGetWidthOfPlane(pixels, 0), height: CVPixelBufferGetHeightOfPlane(pixels, 0),
                        stride: CVPixelBufferGetBytesPerRowOfPlane(pixels, 0))
                }
                CVPixelBufferUnlockBaseAddress(pixels, .readOnly)
            }
            let sharp = focus.update(variance: variance, focusing: camera.isAdjustingFocus)
            let frame = CameraDisplay(preview: preview, quad: nil, checks: CaptureChecks(sharp: sharp))
            publish { $0.display = frame }
            return
        }
        let quad = pageQuad(in: preview, pixels: pixels)
        if let currentQuad, let quad, quad.moved(from: currentQuad) {
            alignment = AlignmentStability()
            focus = FocusStability()
            window.reset()
        }
        currentQuad = quad
        var checks = CaptureChecks()
        checks.requiresTopLight = requiresTopLight
        checks.framed = quad?.hasMargin == true
        let previewSize = CGSize(width: preview.width, height: preview.height)
        let aligned = checks.framed && quad?.isAligned(in: previewSize) == true
        checks.aligned = alignment.update(aligned: aligned)
        var sharpness = 0.0
        if let quad, checks.framed, CVPixelBufferLockBaseAddress(pixels, .readOnly) == kCVReturnSuccess {
            if let base = CVPixelBufferGetBaseAddressOfPlane(pixels, 0) {
                let detail = PageDetail.measure(luma: base.assumingMemoryBound(to: UInt8.self),
                    width: CVPixelBufferGetWidthOfPlane(pixels, 0), height: CVPixelBufferGetHeightOfPlane(pixels, 0),
                    stride: CVPixelBufferGetBytesPerRowOfPlane(pixels, 0), quad: quad)
                sharpness = detail.sharpness
                checks.lighting = detail.lighting
            }
            CVPixelBufferUnlockBaseAddress(pixels, .readOnly)
        }
        let focusing = camera.isAdjustingFocus
        checks.sharp = focus.update(variance: sharpness, focusing: focusing)
        let frame = CameraDisplay(preview: preview, quad: quad, checks: checks)
        publish { $0.display = frame }
        let eligible = aligned && checks.lightOK && !focusing && sharpness >= FocusStability.minimumVariance
        if let best = window.observe(time: time, score: sharpness, eligible: eligible, ready: checks.ready,
                                     copy: { Self.copyPlanes(pixels) }) {
            do {
                try CameraLightPolicy.apply(to: camera)
                let selected = CIImage(cvPixelBuffer: best)
                guard let result = context.createCGImage(selected, from: selected.extent) else {
                    throw CameraFailure(AppLocale.string("Could not read the selected frame."))
                }
                deliver(result)
            } catch { fail(error.localizedDescription) }
        }
    }

    private func pageQuad(in preview: CGImage, pixels: CVPixelBuffer) -> CaptureQuad? {
        func quad(_ page: VNRectangleObservation) -> CaptureQuad? {
            CaptureQuad([page.topLeft, page.topRight, page.bottomRight, page.bottomLeft].map {
                CGPoint(x: $0.x, y: 1 - $0.y)
            })
        }
        let handler = VNImageRequestHandler(cgImage: preview, orientation: .up)
        let detected = (try? handler.perform([document])) == nil ? nil : document.results?.first.flatMap(quad)
        if let detected, detected.hasMargin { return detected }
        guard (try? handler.perform([rectangles])) != nil, let candidates = rectangles.results,
              CVPixelBufferLockBaseAddress(pixels, .readOnly) == kCVReturnSuccess else { return detected }
        defer { CVPixelBufferUnlockBaseAddress(pixels, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddressOfPlane(pixels, 0) else { return detected }
        return candidates.compactMap(quad).filter {
            $0.hasPaperEdges(luma: base.assumingMemoryBound(to: UInt8.self),
                             width: CVPixelBufferGetWidthOfPlane(pixels, 0),
                             height: CVPixelBufferGetHeightOfPlane(pixels, 0),
                             stride: CVPixelBufferGetBytesPerRowOfPlane(pixels, 0))
        }.max(by: { $0.area < $1.area }) ?? detected
    }

    /// Never retain the camera's capture-pool buffers across callbacks. Keep the YUV
    /// planes at capture resolution and expand only the winning frame to RGB.
    private static func copyPlanes(_ source: CVPixelBuffer) -> CVPixelBuffer? {
        var copy: CVPixelBuffer?
        let status = CVPixelBufferCreate(nil, CVPixelBufferGetWidth(source), CVPixelBufferGetHeight(source),
            CVPixelBufferGetPixelFormatType(source), [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &copy)
        guard status == kCVReturnSuccess, let copy,
              CVPixelBufferLockBaseAddress(source, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(source, .readOnly) }
        guard CVPixelBufferLockBaseAddress(copy, []) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(copy, []) }
        for plane in 0 ..< CVPixelBufferGetPlaneCount(source) {
            guard let src = CVPixelBufferGetBaseAddressOfPlane(source, plane),
                  let dst = CVPixelBufferGetBaseAddressOfPlane(copy, plane) else { return nil }
            let srcRow = CVPixelBufferGetBytesPerRowOfPlane(source, plane)
            let dstRow = CVPixelBufferGetBytesPerRowOfPlane(copy, plane)
            for y in 0 ..< CVPixelBufferGetHeightOfPlane(source, plane) {
                memcpy(dst + y * dstRow, src + y * srcRow, min(srcRow, dstRow))
            }
        }
        CVBufferPropagateAttachments(source, copy)
        return copy
    }
}
