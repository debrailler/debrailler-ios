import CoreGraphics
import Foundation
import Combine
import os
import PageRectification

enum ScanSubject: String, CaseIterable, Identifiable {
    case document, sign
    var id: Self { self }
}

enum ScanStage {
    case input
    case importing
    case review(CGImage)
    case processing(CGImage, progress: Double)
    case result(CGImage, BrailleResult, elapsed: Duration)
    case importError(String)
    case recognitionError(CGImage, String)
}

@MainActor
final class ScanSession: ObservableObject {
    @Published private(set) var stage: ScanStage = .input
    @Published private(set) var subject: ScanSubject = .document
    @Published var side: PageSideMode
    @Published var orientation: PageOrientation = .automatic
    @Published private(set) var detectedCorners: PageCorners?
    @Published private var editedCorners: PageCorners?
    @Published private var cornerTask: Task<Void, Never>?

    var pageCorners: PageCorners? { editedCorners ?? detectedCorners }
    var isDetectingCorners: Bool { cornerTask != nil }

    private static let signposter = OSSignposter(logHandle: OSLog(subsystem: "org.debrailler.research", category: .pointsOfInterest))
    private let documentReader: any BrailleRecognizer
    private let signReader: any BrailleRecognizer
    private var defaultSide: PageSideMode
    private var jobID: UUID?
    private var importTask: Task<Void, Never>?
    private var recognitionTask: Task<Void, Never>?

    init(recognizer: any BrailleRecognizer = CoreMLHybridRecognizer(),
         signRecognizer: any BrailleRecognizer = CoreMLNaturalSceneRecognizer(),
         defaultSide: PageSideMode = .unknown) {
        self.documentReader = recognizer
        self.signReader = signRecognizer
        self.defaultSide = defaultSide
        self.side = defaultSide
    }

    func selectSubject(_ value: ScanSubject) {
        guard case .input = stage else { return }
        subject = value
    }

    func applyDefaultSide(_ mode: PageSideMode) {
        defaultSide = mode
        if case .input = stage {
            side = mode
        }
    }

    func review(_ image: CGImage) {
        guard case .input = stage else { return }
        startReview(image)
    }

    private func startReview(_ image: CGImage) {
        stage = .review(image)
        guard subject == .document else { return }
        cornerTask = Task {
            let corners = await documentReader.detectCorners(in: image)
            guard !Task.isCancelled else { return }
            detectedCorners = corners
            cornerTask = nil
        }
    }

    func applyCorners(_ corners: PageCorners) {
        guard subject == .document else { return }
        switch stage {
        case .review, .recognitionError: editedCorners = corners
        default: break
        }
    }

    func resetCorners() {
        switch stage {
        case .review, .recognitionError: editedCorners = nil
        default: break
        }
    }

    func importPhoto(load: @escaping @Sendable () async throws -> CGImage) {
        switch stage {
        case .input, .importError: break
        default: return
        }
        let id = UUID()
        jobID = id
        stage = .importing
        importTask = Task {
            do {
                let image = try await load()
                guard jobID == id else { return }
                startReview(image)
            } catch {
                guard jobID == id else { return }
                stage = .importError(error.localizedDescription)
            }
            jobID = nil
            importTask = nil
        }
    }

    func recognize() {
        let image: CGImage
        switch stage {
        case .review(let page), .recognitionError(let page, _): image = page
        default: return
        }
        let id = UUID()
        let recognizer = subject == .sign ? signReader : documentReader
        let mode: PageSideMode = subject == .sign ? .unknown : side
        let direction: PageOrientation = subject == .sign ? .original : orientation
        let detection = cornerTask
        let previous = recognitionTask
        jobID = id
        stage = .processing(image, progress: 0)
        recognitionTask = Task { [self] in
            // A cancelled call can finish its current tile. Wait before starting the next page.
            await previous?.value
            await detection?.value
            guard jobID == id, !Task.isCancelled else { return }
            let start = ContinuousClock.now
            let intervalName: StaticString = subject == .sign ? "Recognize sign" : "Recognize page"
            let interval = Self.signposter.beginInterval(intervalName, id: Self.signposter.makeSignpostID())
            defer { Self.signposter.endInterval(intervalName, interval) }
            do {
                let selection = PageCornerSelection.reviewed(pageCorners)
                let result = try await recognizer.recognize(image: image, mode: mode, selection: selection,
                                                              orientation: direction) { [weak self] fraction in
                    Task { @MainActor in self?.updateProgress(fraction, id: id) }
                }
                guard jobID == id else { return }
                stage = .result(image, result, elapsed: start.duration(to: .now))
            } catch {
                guard jobID == id else { return }
                stage = .recognitionError(image, error.localizedDescription)
            }
            jobID = nil
            recognitionTask = nil
        }
    }

    func cancel() {
        switch stage {
        case .importing:
            jobID = nil
            importTask?.cancel()
            importTask = nil
            stage = .input
        case .processing(let image, _):
            jobID = nil
            recognitionTask?.cancel()
            stage = .review(image)
        default:
            break
        }
    }

    func reviewAgain() {
        guard case let .result(image, _, _) = stage else { return }
        stage = .review(image)
    }

    func retake() {
        switch stage {
        case .review, .result, .importError, .recognitionError:
            cornerTask?.cancel()
            cornerTask = nil
            detectedCorners = nil
            editedCorners = nil
            side = defaultSide
            orientation = .automatic
            stage = .input
        default: break
        }
    }

    private func updateProgress(_ value: Double, id: UUID) {
        guard jobID == id, value.isFinite, case let .processing(image, current) = stage else { return }
        stage = .processing(image, progress: min(1, max(current, value)))
    }
}
