import Foundation

/// Shared YOLO decoding. Torchvision NMS operates before clipping or undoing the letterbox.
func survivingAnchors(_ tensor: SceneTensor, threshold: Double, iou: Double, limit: Int? = nil)
    -> [(anchor: Int, box: SceneRegion)] {
    var candidates: [(anchor: Int, box: SceneRegion)] = []
    for i in 0..<tensor.anchors {
        let score = tensor[4, i]
        guard score >= Float(threshold) else { continue }
        let x = tensor[0, i], y = tensor[1, i]
        let halfW = 0.5 * tensor[2, i], halfH = 0.5 * tensor[3, i]
        let box = SceneRegion(x0: Double(x - halfW), y0: Double(y - halfH),
                              x1: Double(x + halfW), y1: Double(y + halfH), score: Double(score))
        guard box.x0.isFinite, box.x1.isFinite, box.y0.isFinite, box.y1.isFinite else { continue }
        candidates.append((i, box))
    }
    candidates.sort { $0.box.score > $1.box.score }
    var kept: [(anchor: Int, box: SceneRegion)] = []
    for entry in candidates where !kept.contains(where: { entry.box.iou($0.box) > iou }) {
        kept.append(entry)
        if kept.count == limit { break }
    }
    return kept
}

public enum SceneRegions {
    public static func decode(_ tensor: SceneTensor, canvas: SceneCanvas, threshold: Double,
                              settings: NaturalSceneSettings.Stage1) -> [SceneRegion] {
        guard tensor.channels == 5 else { return [] }
        let width = Double(canvas.sourceWidth), height = Double(canvas.sourceHeight)
        func unpad(_ value: Double, pad: Int, bound: Double) -> Double {
            min(bound, max(0, (value - Double(pad)) / canvas.scale))
        }
        return survivingAnchors(tensor, threshold: threshold, iou: settings.iouThr, limit: 100).compactMap { _, box in
            let native = SceneRegion(x0: unpad(box.x0, pad: canvas.padX, bound: width),
                                     y0: unpad(box.y0, pad: canvas.padY, bound: height),
                                     x1: unpad(box.x1, pad: canvas.padX, bound: width),
                                     y1: unpad(box.y1, pad: canvas.padY, bound: height), score: box.score)
            return native.width > 1 && native.height > 1 ? native : nil
        }
    }

    public static func needsFallback(_ primary: [SceneRegion], height: Int, settings: NaturalSceneSettings.Stage1) -> Bool {
        primary.isEmpty || primary.count >= settings.fallbackMinBoxes ||
            primary.contains { $0.height < settings.fallbackSmallHeightFrac * Double(height) }
    }

    public static func protect(_ primary: [SceneRegion], fallback: [SceneRegion],
                               settings: NaturalSceneSettings.Stage1) -> [SceneRegion] {
        var kept = primary
        for extra in fallback.sorted(by: { $0.score > $1.score }) {
            let area = max(1e-6, extra.width * extra.height)
            let duplicate = kept.contains { existing in
                extra.iou(existing) >= settings.iouThr || extra.intersection(existing) / area >= settings.fallbackCoverThr
            }
            if !duplicate { kept.append(extra) }
        }
        return kept
    }

    public static func mergeFragments(_ regions: [SceneRegion], settings: NaturalSceneSettings.Stage1) -> [SceneRegion] {
        guard regions.count > 1 else { return regions }
        var pending = regions
        while true {
            var next: [SceneRegion] = []
            var used = Set<Int>()
            for i in pending.indices where !used.contains(i) {
                var a = pending[i]
                for j in (i + 1)..<pending.count where !used.contains(j) {
                    let b = pending[j]
                    let overlap = max(0, min(a.y1, b.y1) - max(a.y0, b.y0))
                    let short = max(1e-3, min(a.height, b.height))
                    let gap = max(a.x0, b.x0) - min(a.x1, b.x1)
                    if overlap / short >= settings.mergeVOverlapThr &&
                        max(a.height, b.height) / short <= settings.maxHeightRatio &&
                        gap <= settings.mergeGapHeights * short {
                        a = SceneRegion(x0: min(a.x0, b.x0), y0: min(a.y0, b.y0),
                                        x1: max(a.x1, b.x1), y1: max(a.y1, b.y1), score: max(a.score, b.score))
                        used.insert(j)
                    }
                }
                next.append(a)
            }
            if used.isEmpty { return next.sorted { ($0.y0, $0.x0) < ($1.y0, $1.x0) } }
            pending = next
        }
    }

    /// The frozen dense-surface fix completes clipped ends of stacked paragraph rows.
    public static func completeParagraphs(_ regions: [SceneRegion],
                                          settings s: NaturalSceneSettings.Stage1) -> [SceneRegion] {
        let wide = regions.indices.filter { regions[$0].height > 0 && regions[$0].width >= s.paragraphMinAspect * regions[$0].height }
        guard wide.count >= s.paragraphMinRows else { return regions }
        func quantile(_ values: [Double], _ q: Double) -> Double {
            let sorted = values.sorted()
            let position = Double(sorted.count - 1) * q
            let lower = Int(floor(position)), upper = Int(ceil(position))
            return sorted[lower] + (sorted[upper] - sorted[lower]) * (position - Double(lower))
        }

        let height = quantile(wide.map { regions[$0].height }, 0.5)
        let paragraph = wide.filter { (height / s.maxHeightRatio...height * s.maxHeightRatio).contains(regions[$0].height) }
        guard paragraph.count >= s.paragraphMinRows else { return regions }
        let centers = paragraph.map { (regions[$0].y0 + regions[$0].y1) / 2 }.sorted()
        var rows: [Double] = []
        for y in centers where rows.last.map({ y - $0 >= s.paragraphRowSepHeights * height }) ?? true {
            rows.append(y)
        }
        guard rows.count >= s.paragraphMinRows else { return regions }
        let steps = zip(rows.dropFirst(), rows).map(-)
        guard quantile(steps, 0.5) <= s.paragraphMaxRowStepHeights * height else { return regions }

        let left = quantile(paragraph.map { regions[$0].x0 }, s.paragraphColQuantile)
        let right = quantile(paragraph.map { regions[$0].x1 }, 1 - s.paragraphColQuantile)
        let width = right - left
        guard width >= s.paragraphMinColWidthHeights * height else { return regions }
        let aligned = paragraph.filter {
            min(regions[$0].x1, right) - max(regions[$0].x0, left) >= s.paragraphMinWideOverlap * width
        }
        guard Double(aligned.count) / Double(paragraph.count) >= s.paragraphMinWideFrac else { return regions }
        var extended = regions
        for i in paragraph {
            extended[i].x0 = min(extended[i].x0, left)
            extended[i].x1 = max(extended[i].x1, right)
        }
        return mergeFragments(extended, settings: s)
    }

    public static func pad(_ region: SceneRegion, width: Int, height: Int,
                           settings: NaturalSceneSettings.Stage1) -> SceneCrop {
        let h = max(1, region.height)
        let dx = max(settings.padXFrac * max(1, region.width), settings.padXMinHeights * h)
        let dy = settings.padYFrac * h
        return SceneCrop(x0: max(0, Int(floor(region.x0 - dx))), y0: max(0, Int(floor(region.y0 - dy))),
                         x1: min(width, Int(ceil(region.x1 + dx))), y1: min(height, Int(ceil(region.y1 + dy))))
    }

    /// Minimum decoded cells required to accept a whole-frame Stage-2 fallback
    /// when Stage 1 finds no regions (e.g., tightly cropped strips). Keeps
    /// single-cell noise on negative non-Braille images rejected.
    public static let wholeFrameFallbackMinCells = 2

    public static func wholeFrameFallbackCrop(width: Int, height: Int) -> SceneCrop {
        SceneCrop(x0: 0, y0: 0, x1: width, y1: height)
    }

    public static func acceptsWholeFrameFallback(cellCount: Int) -> Bool {
        cellCount >= wholeFrameFallbackMinCells
    }

    public static func crops(_ regions: [SceneRegion], width: Int, height: Int,
                             settings: NaturalSceneSettings.Stage1) -> [SceneCrop] {
        let merged = mergeFragments(regions, settings: settings)
        return completeParagraphs(merged, settings: settings).map { pad($0, width: width, height: height, settings: settings) }
    }
}
