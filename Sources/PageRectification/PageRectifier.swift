import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import ImageIO
import Vision

/// Corners of the upright original in normalized top-left-origin coordinates, clockwise from top left.
public struct PageCorners: Equatable, Sendable {
    public let points: [CGPoint]

    public static let fullImage = PageCorners([
        .zero, CGPoint(x: 1, y: 0), CGPoint(x: 1, y: 1), CGPoint(x: 0, y: 1)
    ])!

    public init?(_ points: [CGPoint]) {
        guard points.count == 4, points.allSatisfy({ (0...1).contains($0.x) && (0...1).contains($0.y) }) else {
            return nil
        }
        for i in points.indices {
            let a = points[i], b = points[(i + 1) % 4], c = points[(i + 2) % 4]
            // Positive turns guarantee a convex outline with no crossed or collapsed handles.
            guard (b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x) > 0 else { return nil }
        }
        self.points = points
    }

    public init?(_ points: [CGPoint], imageSize: CGSize) {
        self.init(points)
        guard let settings = try? ReaderSettings.load(), resolved(in: imageSize, pitch: settings.pitch) else {
            return nil
        }
    }

    fileprivate func resolved(in size: CGSize, pitch: ReaderSettings.Pitch) -> Bool {
        let px = points.map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) }
        let minEdge = pitch.minSpacingPx * pitch.maxCellPeriod
        for i in px.indices {
            let a = px[i], b = px[(i + 1) % 4], c = px[(i + 2) % 4]
            let ab = hypot(b.x - a.x, b.y - a.y), bc = hypot(c.x - b.x, c.y - b.y)
            let ac = hypot(c.x - a.x, c.y - a.y)
            let turn = (b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x)
            // Each corner triangle must have at least one source pixel of altitude.
            guard ab >= minEdge, turn > max(ab, bc, ac) else { return false }
        }
        return true
    }

    fileprivate func imagePoints(in extent: CGRect) -> [CGPoint] {
        points.map { CGPoint(x: extent.minX + $0.x * extent.width, y: extent.maxY - $0.y * extent.height) }
    }
}

public enum PageCornerSelection: Equatable, Sendable {
    case automatic
    /// A completed review with no corners retains the full original.
    case reviewed(PageCorners?)
}

/// An upright recognizer input. A missing quad selects the recognizer's full scale search.
public struct PageView {
    public let image: CGImage
    /// Top left, top right, bottom right and bottom left, in upright Core Image coordinates.
    public let sourceCorners: [CGPoint]?
    public var rectified: Bool { sourceCorners != nil }
    /// A manual crop can be rectifiable even when it shows only part of a sheet.
    public let supportsSheetWidth: Bool

    public var candidateDotPitches: [Double]? {
        guard supportsSheetWidth else { return nil }
        let prior = Double(image.width) / ReaderSettings.sheetWidthDotIntervals
        return [0.85 * prior, prior, 1.15 * prior]
    }
}

public enum PageRectifierError: LocalizedError {
    case orientationRenderFailed, correctionFailed

    public var errorDescription: String? {
        switch self {
        case .orientationRenderFailed: "The photo could not be rotated for reading."
        case .correctionFailed: "The page could not be straightened. Adjust its corners and try again."
        }
    }
}

public struct PageRectifier {
    private let context: CIContext

    public init(context: CIContext = CIContext()) {
        self.context = context
    }

    /// Detect on the same upright original shown in review, without warping or resampling it.
    public func detectCorners(in upright: CGImage) -> PageCorners? {
        detectCorners(in: CIImage(cgImage: upright))
    }

    private func detectCorners(in image: CIImage) -> PageCorners? {
        let request = VNDetectDocumentSegmentationRequest()
        let handler = VNImageRequestHandler(ciImage: image, orientation: .up, options: [:])
        guard (try? handler.perform([request])) != nil, let page = request.results?.first,
              let corners = PageCorners([page.topLeft, page.topRight, page.bottomRight, page.bottomLeft]
                .map { CGPoint(x: $0.x, y: 1 - $0.y) }, imageSize: image.extent.size),
              plausibleDetection(corners.imagePoints(in: image.extent), in: image.extent),
              hasContrast(image) else { return nil }
        return corners
    }

    /// Run on the recognition worker. Apply EXIF exactly once, including on fallback.
    public func prepare(_ source: CGImage, orientation: CGImagePropertyOrientation,
                        selection: PageCornerSelection = .automatic) throws -> PageView {
        let oriented = CIImage(cgImage: source).oriented(orientation)
        let image = oriented.transformed(by: CGAffineTransform(
            translationX: -oriented.extent.minX, y: -oriented.extent.minY))
        let corners: PageCorners?
        switch selection {
        case .automatic: corners = detectCorners(in: image)
        case .reviewed(let reviewed): corners = reviewed
        }
        if let corners, corners != .fullImage {
            guard corners.resolved(in: image.extent.size, pitch: try ReaderSettings.load().pitch) else {
                throw PageRectifierError.correctionFailed
            }
            let points = corners.imagePoints(in: image.extent)
            if let corrected = correct(image, corners: points) {
                return PageView(image: corrected, sourceCorners: points,
                                supportsSheetWidth: plausibleDetection(points, in: image.extent))
            }
            if case .reviewed = selection { throw PageRectifierError.correctionFailed }
        }
        if orientation == .up { return PageView(image: source, sourceCorners: nil, supportsSheetWidth: false) }
        guard let fallback = context.createCGImage(image, from: image.extent) else {
            throw PageRectifierError.orientationRenderFailed
        }
        return PageView(image: fallback, sourceCorners: nil, supportsSheetWidth: false)
    }

    // Vision can propose an interior rectangle even for a solid-color frame.
    // A uniform image provides no evidence for a page boundary or a pitch prior.
    private func hasContrast(_ image: CIImage) -> Bool {
        let extrema = CIFilter.areaMinMax()
        extrema.inputImage = image
        extrema.extent = image.extent
        guard let pixels = extrema.outputImage else { return false }
        var rgba = [UInt8](repeating: 0, count: 8)
        rgba.withUnsafeMutableBytes { buffer in
            context.render(pixels, toBitmap: buffer.baseAddress!, rowBytes: 8, bounds: pixels.extent,
                           format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
        }
        return (0..<3).contains { rgba[$0 + 4] > rgba[$0] }
    }

    // Automatic detections have stricter paper-shape and margin checks than explicit user edits.
    func plausibleDetection(_ corners: [CGPoint], in bounds: CGRect) -> Bool {
        guard corners.count == 4, let settings = try? ReaderSettings.load() else { return false }
        // Preserve a source pixel outside each automatically proposed corner.
        guard corners.allSatisfy({ $0.x >= bounds.minX + 1 && $0.x <= bounds.maxX - 1 &&
                                   $0.y >= bounds.minY + 1 && $0.y <= bounds.maxY - 1 }) else { return false }
        let edges = corners.indices.map { i in
            let a = corners[i], b = corners[(i + 1) % 4]
            return CGVector(dx: b.x - a.x, dy: b.y - a.y)
        }
        let lengths = edges.map { hypot($0.dx, $0.dy) }
        let width = (lengths[0] + lengths[2]) / 2
        let height = (lengths[1] + lengths[3]) / 2
        guard min(width, height) >= settings.outline.minAspect * max(width, height) else {
            return false
        }
        var doubleArea: CGFloat = 0
        for i in corners.indices {
            let j = (i + 1) % 4
            let a = edges[i], b = edges[j]
            guard abs(a.dx * b.dx + a.dy * b.dy) <= settings.outline.maxAngleCosine * lengths[i] * lengths[j] else { return false }
            doubleArea += corners[i].x * corners[j].y - corners[i].y * corners[j].x
        }
        return abs(doubleArea) / 2 >= settings.outline.minAutoArea * bounds.width * bounds.height
    }

    private func correct(_ image: CIImage, corners: [CGPoint]) -> CGImage? {
        let lengths = corners.indices.map { i in
            let a = corners[i], b = corners[(i + 1) % 4]
            return hypot(b.x - a.x, b.y - a.y)
        }
        let width = (lengths[0] + lengths[2]) / 2
        let height = (lengths[1] + lengths[3]) / 2
        let filter = CIFilter.perspectiveCorrection()
        filter.inputImage = image
        filter.topLeft = corners[0]
        filter.topRight = corners[1]
        filter.bottomRight = corners[2]
        filter.bottomLeft = corners[3]
        guard let output = filter.outputImage, !output.extent.isEmpty else { return nil }
        // A heavily foreshortened manual outline can otherwise expand a narrow photo into a huge square.
        let w = width.rounded() + 1, h = height.rounded() + 1
        let bounds = image.extent
        let scale = min(1, sqrt(bounds.width * bounds.height / (w * h)), max(bounds.width, bounds.height) / max(w, h))
        let target = CGRect(x: 0, y: 0, width: max(1, floor(w * scale)), height: max(1, floor(h * scale)))
        let upright = output.transformed(by: CGAffineTransform(
            translationX: -output.extent.minX, y: -output.extent.minY))
        let sized = upright.transformed(by: CGAffineTransform(
            scaleX: target.width / upright.extent.width, y: target.height / upright.extent.height))
        return context.createCGImage(sized, from: target)
    }
}
