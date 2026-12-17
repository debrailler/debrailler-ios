import Foundation

public enum SceneCells {
    public static func tiles(width: Int, height: Int, arm: SceneArm,
                             settings s: NaturalSceneSettings.Stage2) -> [Range<Int>] {
        let aspect = arm == .factorized ? s.factorizedTileAspectThr : s.hybridTileAspectThr
        let target = arm == .factorized ? s.factorizedTileWindowAspect : s.hybridTileWindowAspect
        guard height > 0, Double(width) / Double(height) > aspect else { return [0..<width] }
        let window = min(width, max(120, Int((target * Double(height)).rounded(.toNearestOrEven))))
        guard window < width else { return [0..<width] }
        let step = max(1, Int((Double(window) * (1 - s.tileOverlap)).rounded(.toNearestOrEven)))
        var tiles: [Range<Int>] = []
        for start in stride(from: 0, to: width - window, by: step) {
            tiles.append(start..<(start + window))
        }
        tiles.append((width - window)..<width)
        return tiles
    }

    /// The factorized detector regresses boxes. The verifier is a dense center/bit heatmap.
    public static func decodeView(_ tensor: SceneTensor, arm: SceneArm, view: SceneView,
                                  canvas: SceneCanvas, settings s: NaturalSceneSettings.Stage2) -> [SceneCell] {
        let threshold = max(s.ttaMinViewConf, s.threshold(arm) - s.ttaViewConfMargin)
        switch arm {
        case .factorized:
            guard tensor.channels == 11 else { return [] }
            return survivingAnchors(tensor, threshold: threshold, iou: s.nmsIouThr).compactMap { i, box in
                let cx = ((box.x0 + box.x1) / 2 - Double(canvas.padX)) / canvas.scale
                let cy = ((box.y0 + box.y1) / 2 - Double(canvas.padY)) / canvas.scale
                guard (-4...Double(canvas.sourceWidth + 4)).contains(cx),
                      (-4...Double(canvas.sourceHeight + 4)).contains(cy) else { return nil }
                let bits = (5..<11).map { Double(tensor[$0, i]) }
                return project(box, bits: bits, view: view, canvas: canvas)
            }
        case .hybrid:
            return heatmapCells(tensor, threshold: Float(threshold), view: view, canvas: canvas)
        }
    }

    private static func heatmapCells(_ tensor: SceneTensor, threshold: Float, view: SceneView,
                                     canvas: SceneCanvas) -> [SceneCell] {
        let mapWidth = canvas.width / 4, mapHeight = canvas.height / 4
        guard tensor.channels == 9, tensor.anchors == mapWidth * mapHeight else { return [] }
        var result: [SceneCell] = []
        for i in 0..<tensor.anchors where tensor[2, i] >= threshold {
            let x = i % mapWidth, y = i / mapWidth
            let peak = tensor[2, i]
            let cx = 4 * x + 2, cy = 4 * y + 2
            guard (canvas.padX - 6...canvas.padX + canvas.resizedWidth + 6).contains(cx),
                  (canvas.padY - 6...canvas.padY + canvas.resizedHeight + 6).contains(cy) else { continue }
            let xs = max(0, x - 1)...min(mapWidth - 1, x + 1)
            let ys = max(0, y - 1)...min(mapHeight - 1, y + 1)
            var strongerNeighbor = false
            var weightSum: Float = 0
            for row in ys {
                for col in xs {
                    let neighbor = tensor[2, row * mapWidth + col]
                    if neighbor > peak { strongerNeighbor = true }
                    weightSum += max(1e-4, neighbor)
                }
            }
            guard !strongerNeighbor else { continue }
            var bits = [Float](repeating: 0, count: 6)
            for row in ys {
                for col in xs {
                    let neighbor = row * mapWidth + col
                    let weight = max(1e-4, tensor[2, neighbor]) / weightSum
                    for bit in 0..<6 { bits[bit] += tensor[bit + 3, neighbor] * weight }
                }
            }
            let box = SceneRegion(x0: Double(cx - 12), y0: Double(cy - 18),
                                  x1: Double(cx + 12), y1: Double(cy + 18), score: Double(peak))
            result.append(project(box, bits: bits.map(Double.init), view: view, canvas: canvas))
        }
        return result
    }

    static func mask(_ bits: [Double]) -> Int {
        var result = 0
        var strongest = 0
        for bit in bits.indices {
            if bits[bit] >= 0.5 { result |= 1 << bit }
            if bits[bit] > bits[strongest] { strongest = bit }
        }
        return result == 0 ? 1 << strongest : result
    }

    private static func project(_ box: SceneRegion, bits: [Double], view: SceneView, canvas: SceneCanvas) -> SceneCell {
        let w = Double(canvas.sourceWidth), h = Double(canvas.sourceHeight)
        var x0 = (box.x0 - Double(canvas.padX)) / canvas.scale
        var y0 = (box.y0 - Double(canvas.padY)) / canvas.scale
        var x1 = (box.x1 - Double(canvas.padX)) / canvas.scale
        var y1 = (box.y1 - Double(canvas.padY)) / canvas.scale
        let probs: [Double]
        switch view {
        case .orig: probs = bits
        case .hflip:
            (x0, x1) = (w - x1, w - x0)
            probs = [bits[3], bits[4], bits[5], bits[0], bits[1], bits[2]]
        case .vflip:
            (y0, y1) = (h - y1, h - y0)
            probs = [bits[2], bits[1], bits[0], bits[5], bits[4], bits[3]]
        }
        x0 = min(w, max(0, x0))
        x1 = min(w, max(0, x1))
        y0 = min(h, max(0, y0))
        y1 = min(h, max(0, y1))
        return SceneCell(x0: x0, y0: y0, x1: x1, y1: y1, mask: mask(probs), score: box.score,
                         bitProbs: probs, borderDist: max(0, min(x0, y0, w - x1, h - y1)))
    }
}
