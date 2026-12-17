import CoreGraphics
import Foundation

/// Four corners in reading order, measured in the upright preview (top-left origin).
struct CaptureQuad: Equatable {
    let corners: [CGPoint]

    init?(_ corners: [CGPoint]) {
        guard corners.count == 4, corners.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { return nil }
        self.corners = corners
    }

    var hasMargin: Bool {
        corners.allSatisfy { (0.03 ... 0.97).contains($0.x) && (0.03 ... 0.97).contains($0.y) }
    }

    func moved(from other: Self) -> Bool {
        zip(corners, other.corners).contains { hypot($0.x - $1.x, $0.y - $1.y) > 0.035 }
    }

    var area: CGFloat {
        abs(corners.indices.reduce(CGFloat.zero) { sum, i in
            let a = corners[i], b = corners[(i + 1) % 4]
            return sum + a.x * b.y - a.y * b.x
        }) / 2
    }

    /// A rectangular sheet seen head-on has equal, parallel opposite edges at any in-plane rotation.
    func isAligned(in imageSize: CGSize) -> Bool {
        guard imageSize.width > 0, imageSize.height > 0 else { return false }
        let edges = corners.indices.map { i in
            let a = corners[i], b = corners[(i + 1) % 4]
            return CGVector(dx: (b.x - a.x) * imageSize.width, dy: (b.y - a.y) * imageSize.height)
        }
        let lengths = edges.map { hypot($0.dx, $0.dy) }
        let shortSide = min(lengths[0] + lengths[2], lengths[1] + lengths[3]) / 2
        // Around a closed quad, the two opposing edge pairs have equal residual magnitudes.
        let mismatch = hypot(edges[0].dx + edges[2].dx, edges[0].dy + edges[2].dy)
        guard mismatch <= 0.20 * shortSide else { return false }
        let skewAllowance = sin(CGFloat.pi * 20 / 180)
        return edges.indices.allSatisfy { i in
            let j = (i + 1) % 4
            let a = edges[i], b = edges[j]
            return a.dx * b.dy - a.dy * b.dx > 0 &&
                   abs(a.dx * b.dx + a.dy * b.dy) <= skewAllowance * lengths[i] * lengths[j]
        }
    }

    /// Check a geometric fallback against the current image. A paper outline should
    /// separate its interior from its surroundings on several sides.
    func hasPaperEdges(luma: UnsafePointer<UInt8>, width: Int, height: Int, stride: Int) -> Bool {
        guard hasMargin, area >= 0.16 else { return false }
        let points = corners.map { CGPoint(x: $0.x * CGFloat(width), y: $0.y * CGFloat(height)) }
        let offset = CGFloat(min(width, height)) * 0.012
        func sample(_ p: CGPoint) -> Int {
            let x = min(width - 1, max(0, Int(p.x))), y = min(height - 1, max(0, Int(p.y)))
            return Int(luma[y * stride + x])
        }
        var brighter = 0, darker = 0
        for i in points.indices {
            let a = points[i], b = points[(i + 1) % 4]
            let dx = b.x - a.x, dy = b.y - a.y
            let length = hypot(dx, dy)
            guard length > 0 else { return false }
            let nx = -dy / length * offset, ny = dx / length * offset
            var positive = 0, negative = 0
            for t in [CGFloat(0.2), 0.4, 0.6, 0.8] {
                let x = a.x + t * dx, y = a.y + t * dy
                let difference = sample(CGPoint(x: x + nx, y: y + ny)) - sample(CGPoint(x: x - nx, y: y - ny))
                if difference >= 8 { positive += 1 }
                if difference <= -8 { negative += 1 }
            }
            if positive >= 3 { brighter += 1 }
            if negative >= 3 { darker += 1 }
        }
        return max(brighter, darker) >= 3
    }
}

enum PageLighting: Equatable {
    case top, bottom, diffuse, unclear
}

struct PageDetail {
    let sharpness: Double
    let lighting: PageLighting

    /// Sample the native luma plane at sparse locations strictly inside the quadrilateral.
    /// The horizontal spans keep desk texture and high-contrast page edges out of both measures.
    static func measure(luma: UnsafePointer<UInt8>, width: Int, height: Int, stride: Int, quad: CaptureQuad) -> Self {
        let points = quad.corners.map { CGPoint(x: $0.x * Double(width), y: $0.y * Double(height)) }
        let step = max(2, min(width, height) / 240)
        let offset = max(2, min(width, height) / 450)
        let inset = 2 * offset + 2
        let top = max(inset, Int(points.map(\.y).min()!) + inset)
        let bottom = min(height - inset, Int(points.map(\.y).max()!) - inset)
        var total = 0.0, squares = 0.0, luminance = 0.0, pointsSampled = 0
        var detailTotal = 0.0, detailSquares = 0.0, detailCount = 0
        var topVotes = 0, bottomVotes = 0, sideVotes = 0
        if top < bottom {
            for y in Swift.stride(from: top, to: bottom, by: step) {
                var left = Double(width), right = 0.0
                for i in points.indices {
                    let a = points[i], b = points[(i + 1) % points.count]
                    let row = Double(y)
                    guard (a.y <= row && row < b.y) || (b.y <= row && row < a.y) else { continue }
                    let x = a.x + (row - a.y) * (b.x - a.x) / (b.y - a.y)
                    left = min(left, x)
                    right = max(right, x)
                }
                let start = max(inset, Int(left) + inset)
                let end = min(width - inset, Int(right) - inset)
                guard start < end else { continue }
                for x in Swift.stride(from: start, to: end, by: step) {
                    let p = luma + y * stride + x
                    let center = Int(p.pointee)
                    let lap = Double(Int(p[-1]) + Int(p[1]) + Int(p[-stride]) + Int(p[stride]) - 4 * center)
                    total += lap
                    squares += lap * lap
                    pointsSampled += 1
                    luminance += Double(center)

                    // A raised dot has a small bright lobe next to a dark lobe on paper.
                    // Require local high-pass contrast, then compare vertical and horizontal shadows.
                    let up = Int(p[-offset * stride]), down = Int(p[offset * stride])
                    let west = Int(p[-offset]), east = Int(p[offset])
                    // Empty margins dilute the page-wide variance, especially on sparse sheets.
                    // Measure edge sharpness separately where the paper actually has local contrast.
                    if max(center, up, down, west, east) - min(center, up, down, west, east) >= 10 {
                        detailCount += 1
                        detailTotal += lap
                        detailSquares += lap * lap
                    }
                    let radius = 2 * offset
                    let localPaper = max(Int(p[-radius]), Int(p[radius]),
                                         Int(p[-radius * stride]), Int(p[radius * stride]))
                    guard center >= localPaper + 2, center + 1 >= max(up, down, west, east),
                          4 * center - up - down - west - east >= 20 else { continue }
                    let vertical = up - down, horizontal = west - east
                    guard max(abs(vertical), abs(horizontal)) >= 10 else { continue }
                    if Double(abs(vertical)) < 0.8 * Double(abs(horizontal)) {
                        sideVotes += 1
                    } else if vertical > 0 {
                        topVotes += 1
                    } else {
                        bottomVotes += 1
                    }
                }
            }
        }
        let n = Double(max(1, pointsSampled))
        let variance = max(0, squares / n - (total / n) * (total / n))
        let votes = topVotes + bottomVotes + sideVotes
        let textured = detailCount >= max(14, pointsSampled / 1500)
        let visible = textured && luminance / n >= 32
        let m = Double(max(1, detailCount))
        let detailVariance = max(0, detailSquares / m - (detailTotal / m) * (detailTotal / m))
        // Readable relief can have mixed or lateral shadows. A confident bottom-lit cue
        // still blocks an unknown/double-sided sheet. Blank or poorly exposed frames abstain.
        var lighting: PageLighting = visible ? .diffuse : .unclear
        if visible && votes >= 14 {
            if Double(topVotes) >= 0.62 * Double(votes) { lighting = .top }
            if Double(bottomVotes) >= 0.62 * Double(votes) { lighting = .bottom }
        }
        return Self(sharpness: max(variance, textured ? detailVariance : 0), lighting: lighting)
    }
}

struct CaptureChecks {
    var framed = false
    var aligned = false
    var sharp = false
    var lighting = PageLighting.unclear
    var requiresTopLight = true
    var lightOK: Bool { lighting != .unclear && !(requiresTopLight && lighting == .bottom) }
    var ready: Bool { framed && aligned && sharp && lightOK }
}

/// Focus evidence from the center of the sign viewfinder, in the native luma plane.
/// A hint only: a tiny or low-contrast sign can be legible even with low variance.
func signFocusVariance(luma: UnsafePointer<UInt8>, width: Int, height: Int, stride: Int) -> Double {
    guard width >= 8, height >= 8, stride >= width else { return 0 }
    let step = max(1, min(width, height) / 240)
    var sum = 0.0, squares = 0.0, count = 0
    for y in Swift.stride(from: 3 * height / 8, to: 5 * height / 8, by: step) {
        for x in Swift.stride(from: width / 4, to: 3 * width / 4, by: step) {
            let p = luma + y * stride + x
            let lap = Double(Int(p[-1]) + Int(p[1]) + Int(p[-stride]) + Int(p[stride]) - 4 * Int(p[0]))
            sum += lap
            squares += lap * lap
            count += 1
        }
    }
    let n = Double(count)
    return max(0, squares / n - (sum / n) * (sum / n))
}

struct AlignmentStability {
    private var consecutive = 0

    mutating func update(aligned: Bool) -> Bool {
        consecutive = aligned ? min(consecutive + 1, 3) : 0
        return consecutive == 3
    }
}

struct FocusStability {
    static let minimumVariance = 12.0
    private var samples: [Double] = []

    mutating func update(variance: Double, focusing: Bool) -> Bool {
        guard !focusing, variance.isFinite, variance >= Self.minimumVariance else {
            samples.removeAll(keepingCapacity: true)
            return false
        }
        samples.append(variance)
        if samples.count > 3 { samples.removeFirst() }
        // An improving focus score is usable. A sudden loss relative to the recent peak is not.
        return samples.count == 3 && variance >= 0.70 * samples.max()!
    }
}

/// Trailing one-second window of candidate frames while focus stabilizes. A later sharper frame
/// dominates every earlier softer one, so those full-size frames can be released immediately.
struct BestFrameWindow<Frame> {
    private var frames: [(time: Double, score: Double, frame: Frame)] = []
    private var last: Double?

    mutating func reset() {
        frames.removeAll(keepingCapacity: true)
        last = nil
    }

    mutating func observe(time: Double, score: Double, eligible: Bool, ready: Bool, copy: () -> Frame?) -> Frame? {
        guard eligible, time.isFinite, score.isFinite else { reset(); return nil }
        if let last, time <= last || time - last > 0.30 { reset() }
        // Cap retention even if a caller accidentally submits at the camera's native FPS.
        if let last, time - last < 1.0 / 16.0 { return nil }
        guard let frame = copy() else { reset(); return nil }
        last = time
        frames.removeAll { $0.time < time - 1.0 }
        while let previous = frames.last, previous.score <= score { frames.removeLast() }
        frames.append((time, score, frame))
        guard ready else { return nil }
        let best = frames.first?.frame
        reset()
        return best
    }
}
