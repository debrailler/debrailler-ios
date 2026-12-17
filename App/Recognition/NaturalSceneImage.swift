import CoreGraphics
import CoreML
import NaturalSceneCore

/// An upright, sRGB raster. Crops and test-time flips address this buffer directly.
struct NaturalSceneImage {
    let width: Int
    let height: Int
    private let rgba: [UInt8]

    init(_ image: CGImage) throws {
        width = image.width
        height = image.height
        rgba = try InputAdapter.rgba(image, width: width, height: height)
    }

    var bounds: SceneCrop { SceneCrop(x0: 0, y0: 0, x1: width, y1: height) }

    /// Matches the Python uint8 resize before normalization. Stage 1 enlarges linearly,
    /// Stage 2 enlarges cubically, and both use area integration when shrinking.
    func tensor(crop: SceneCrop, canvas: SceneCanvas, view: SceneView, arm: SceneArm?) throws -> MLMultiArray {
        guard crop.x0 >= 0, crop.y0 >= 0, crop.x1 <= width, crop.y1 <= height,
              crop.width > 0, crop.height > 0,
              crop.width == canvas.sourceWidth, crop.height == canvas.sourceHeight else {
            throw RecognitionError.invalidImage
        }
        let filter: ResizeFilter
        if canvas.scale < 1 {
            filter = canvas.resizedWidth <= crop.width && canvas.resizedHeight <= crop.height ? .area : .areaLinear
        } else {
            filter = arm == nil ? .linear : .cubic
        }
        let resized = try resize(crop: crop, canvas: canvas, view: view, filter: filter)
        let array = try MLMultiArray(shape: [1, 3, NSNumber(value: canvas.height), NSNumber(value: canvas.width)],
                                     dataType: .float32)
        array.withUnsafeMutableBufferPointer(ofType: Float.self) { output, strides in
            for y in 0..<canvas.height {
                let ry = min(max(y - canvas.padY, 0), canvas.resizedHeight - 1)
                let outsideY = y < canvas.padY || y >= canvas.padY + canvas.resizedHeight
                for x in 0..<canvas.width {
                    let rx = min(max(x - canvas.padX, 0), canvas.resizedWidth - 1)
                    let outsideX = x < canvas.padX || x >= canvas.padX + canvas.resizedWidth
                    let pixel = arm != .hybrid && (outsideX || outsideY)
                        ? SIMD4<UInt8>(repeating: 114) : resized[ry * canvas.resizedWidth + rx]
                    let offset = y * strides[2] + x * strides[3]
                    output[offset] = Float(pixel.x) / 255
                    output[strides[1] + offset] = Float(pixel.y) / 255
                    output[2 * strides[1] + offset] = Float(pixel.z) / 255
                }
            }
        }
        return array
    }

    private func resize(crop: SceneCrop, canvas: SceneCanvas, view: SceneView,
                        filter: ResizeFilter) throws -> [SIMD4<UInt8>] {
        let w = canvas.resizedWidth, h = canvas.resizedHeight
        let xt = ResizeAxis(source: crop.width, destination: w, filter: filter, flip: view == .hflip, horizontal: true)
        let yt = ResizeAxis(source: crop.height, destination: h, filter: filter, flip: view == .vflip, horizontal: false)
        var pixels = [SIMD4<UInt8>](repeating: .zero, count: w * h)
        var cacheKeys = [Int](repeating: -1, count: 4)
        var rowCache = [[SIMD4<Float>]](repeating: [], count: 4)
        // OpenCV's Float32 area kernel adds vector products, then uses a fused
        // scalar multiply-add for its final one to four interleaved RGB channels.
        let areaScalarStart = (3 * w - 1) / 4 * 4
        let twoByTwo = filter == .area && crop.width == 2 * w && crop.height == 2 * h
        try rgba.withUnsafeBytes { bytes in
            func horizontalRow(_ y: Int) -> [SIMD4<Float>] {
                let begin = 4 * ((crop.y0 + y) * width + crop.x0)
                return (0..<w).map { x in
                    var sum = SIMD4<Float>.zero
                    for i in xt.offsets[x]..<xt.offsets[x + 1] {
                        let tap = xt.taps[i]
                        let p = bytes.loadUnaligned(fromByteOffset: begin + 4 * tap.index, as: SIMD4<UInt8>.self)
                        sum.addProduct(SIMD4<Float>(p), SIMD4(repeating: tap.weight))
                    }
                    return sum
                }
            }
            for y in 0..<h {
                if y.isMultiple(of: 32) { try Task.checkCancellation() }
                var totals = [SIMD4<Float>](repeating: .zero, count: w)
                let tapRange = yt.offsets[y]..<yt.offsets[y + 1]
                for i in tapRange {
                    let index = filter == .cubic ? tapRange.upperBound - 1 - (i - tapRange.lowerBound) : i
                    let tap = yt.taps[index]
                    let slot = tap.index % rowCache.count
                    if cacheKeys[slot] != tap.index {
                        rowCache[slot] = horizontalRow(tap.index)
                        cacheKeys[slot] = tap.index
                    }
                    let row = rowCache[slot]
                    for x in 0..<w {
                        if filter == .linear || filter == .areaLinear {
                            // OpenCV's uint8 linear path shifts two 11-bit coefficient
                            // products separately before it rounds the final four quarters.
                            let coarse = SIMD4<Int32>((row[x] * 128).rounded(.down))
                            let product = coarse &* Int32(tap.weight * 2048)
                            totals[x] += SIMD4<Float>(product &>> 16)
                        } else if filter == .area {
                            let old = totals[x]
                            totals[x] += row[x] * tap.weight
                            if x * 3 + 2 >= areaScalarStart {
                                for c in max(0, areaScalarStart - 3 * x)..<3 {
                                    totals[x][c] = old[c].addingProduct(row[x][c], tap.weight)
                                }
                            }
                        } else {
                            totals[x].addProduct(row[x], SIMD4(repeating: tap.weight))
                        }
                    }
                }
                for x in 0..<w {
                    let value: SIMD4<Float>
                    switch filter {
                    case .linear, .areaLinear: value = ((totals[x] + 2) / 4).rounded(.down)
                    case .cubic: value = totals[x].rounded(.toNearestOrEven)
                    case .area: value = twoByTwo ? (totals[x] + 0.5).rounded(.down) : totals[x].rounded(.toNearestOrEven)
                    }
                    pixels[y * w + x] = SIMD4<UInt8>(clamping: SIMD4<Int32>(value))
                }
            }
        }
        return pixels
    }
}

private enum ResizeFilter { case area, areaLinear, linear, cubic }

/// Separable OpenCV sample footprints, relative to the source crop. Mirroring
/// happens here, before interpolation, so asymmetric padding stays on the correct edge.
private struct ResizeAxis {
    struct Tap {
        let index: Int
        let weight: Float
    }
    var offsets: [Int] = [0]
    var taps: [Tap] = []

    init(source: Int, destination: Int, filter: ResizeFilter, flip: Bool, horizontal: Bool) {
        let ratio = Double(source) / Double(destination)
        for out in 0..<destination {
            func append(_ index: Int, _ weight: Float) {
                let clipped = min(max(index, 0), source - 1)
                taps.append(Tap(index: flip ? source - 1 - clipped : clipped, weight: weight))
            }
            if filter == .area {
                let start = Double(out) * ratio, end = start + ratio
                let length = min(ratio, Double(source) - start)
                for index in Int(floor(start))..<min(source, Int(ceil(end))) {
                    let overlap = min(end, Double(index + 1)) - max(start, Double(index))
                    if overlap > 0.001 { append(index, Float(overlap / length)) }
                }
            } else {
                let center = Float((Double(out) + 0.5) * ratio - 0.5)
                let base: Int
                let t: Float
                if filter == .areaLinear {
                    base = Int(floor(Double(out) * ratio))
                    let phase = Float(Double(out + 1) - Double(base + 1) / ratio)
                    t = phase <= 0 ? 0 : phase - floor(phase)
                } else {
                    base = Int(floor(center))
                    t = center - Float(base)
                }
                let weights: [Float]
                if filter == .cubic {
                    // Bicubic convolution with a = -0.75, matching INTER_CUBIC.
                    let a: Float = -0.75, u = 1 - t, v = 1 + t
                    let left = (-4 * a).addingProduct(v, (8 * a).addingProduct(v, (-5 * a).addingProduct(a, v)))
                    let middle = Float(1).addingProduct(t, t * (-(a + 3)).addingProduct(a + 2, t))
                    let right = Float(1).addingProduct(u, u * (-(a + 3)).addingProduct(a + 2, u))
                    weights = [left, middle, right, 1 - left - middle - right]
                } else if horizontal && (base < 0 || base >= source - 1) {
                    append(base, 1)
                    offsets.append(taps.count)
                    continue
                } else {
                    weights = [1 - t, t]
                }
                for (i, weight) in weights.enumerated() {
                    let quantized = (weight * 2048).rounded(.toNearestOrEven) / 2048
                    append(base + i - (filter == .cubic ? 1 : 0), quantized)
                }
            }
            offsets.append(taps.count)
        }
    }
}
