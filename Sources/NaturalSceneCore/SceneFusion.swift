import Foundation

extension SceneCells {
    /// Returns the Python TTA match metric, which also supplies tile-stitch eligibility.
    private static func match(_ a: SceneCell, _ b: SceneCell, _ s: NaturalSceneSettings.Stage2) -> Double? {
        let w = (a.width + b.width) / 2, h = (a.height + b.height) / 2
        let dx = abs(a.cx - b.cx), dy = abs(a.cy - b.cy), iou = a.iou(b)
        guard iou >= s.cellMatchIouThr || (dx <= s.cellMatchDistFactor * w && dy <= s.cellMatchDistFactor * h)
        else { return nil }
        return iou + 1 / (1 + dx / max(1, w) + dy / max(1, h))
    }

    private static func weightedCell(_ cells: [SceneCell], weights: [Double], score: Double) -> SceneCell {
        let total = weights.reduce(0, +)
        guard total > 1e-6 else { return cells[0] }
        func mean(_ value: (SceneCell) -> Double) -> Double {
            cells.indices.reduce(0.0) { $0 + weights[$1] * value(cells[$1]) } / total
        }
        let bits = (0..<6).map { bit in mean { $0.bitProbs[bit] } }
        return SceneCell(x0: mean { $0.x0 }, y0: mean { $0.y0 }, x1: mean { $0.x1 }, y1: mean { $0.y1 },
                         mask: mask(bits), score: score, bitProbs: bits, borderDist: cells.map(\.borderDist).max()!)
    }

    public static func fuseViews(_ views: [[SceneCell]], arm: SceneArm,
                                 settings s: NaturalSceneSettings.Stage2) -> [SceneCell] {
        var tagged = [(view: Int, cell: SceneCell)]()
        for (i, cells) in views.enumerated() { tagged += cells.map { (i, $0) } }
        tagged.sort { $0.cell.score > $1.cell.score }
        var clusters: [(used: Set<Int>, cells: [SceneCell])] = []
        for (view, cell) in tagged {
            var best: Int?, bestMetric = -1.0
            for i in clusters.indices where !clusters[i].used.contains(view) {
                if let metric = match(cell, clusters[i].cells[0], s), metric > bestMetric {
                    best = i
                    bestMetric = metric
                }
            }
            if let best {
                clusters[best].used.insert(view)
                clusters[best].cells.append(cell)
            } else {
                clusters.append(([view], [cell]))
            }
        }
        return clusters.compactMap { cluster in
            let weights = cluster.cells.map(\.score)
            // Missing views count as zero confidence.
            let score = weights.reduce(0, +) / Double(views.count)
            guard score >= s.threshold(arm) else { return nil }
            return weightedCell(cluster.cells, weights: weights, score: score)
        }
    }

    public static func stitch(_ windows: [[SceneCell]], tiles: [Range<Int>], width: Int, height: Int,
                              settings s: NaturalSceneSettings.Stage2) -> [SceneCell] {
        precondition(windows.count == tiles.count)
        guard windows.count > 1 else { return windows.first ?? [] }
        var observations: [SceneCell] = []
        for (tile, cells) in zip(tiles, windows) {
            for cell in cells {
                let leftCut = tile.lowerBound > 0 ? cell.cx : 1e6
                let rightCut = tile.upperBound < width ? Double(tile.count) - cell.cx : 1e6
                let cut = min(leftCut, rightCut)
                guard cut >= 0.30 * cell.width else { continue }
                var moved = cell.offset(x: Double(tile.lowerBound), y: 0)
                let outer = max(0, min(moved.x0, moved.y0, Double(width) - moved.x1, Double(height) - moved.y1))
                moved.borderDist = cut < 1e5 ? min(cut, outer) : outer
                observations.append(moved)
            }
        }
        func rank(_ c: SceneCell) -> (Double, Double) { (min(c.borderDist, s.borderMarginPx), c.score) }
        observations.sort { rank($0) > rank($1) }
        var clusters: [[SceneCell]] = []
        for cell in observations {
            if let i = clusters.firstIndex(where: { match(cell, $0[0], s) != nil }) {
                clusters[i].append(cell)
            } else { clusters.append([cell]) }
        }
        return clusters.map { cells in
            let weights = cells.map { max(0.05, min($0.borderDist, s.borderMarginPx) / s.borderMarginPx) * $0.score }
            return weightedCell(cells, weights: weights, score: cells.map(\.score).max()!)
        }
    }

    public static func ensemble(factorized: [SceneCell], hybrid: [SceneCell],
                                settings s: NaturalSceneSettings.Stage2) -> [SceneCell] {
        var pairs: [(distance: Double, f: Int, h: Int)] = []
        for (fi, f) in factorized.enumerated() {
            for (hi, h) in hybrid.enumerated() {
                let dx = abs(f.cx - h.cx) / max(4, (f.width + h.width) / 2)
                let dy = abs(f.cy - h.cy) / max(4, (f.height + h.height) / 2)
                let overlap = f.iou(h)
                if overlap >= s.ensembleMatchIouThr || (dx <= s.ensembleMatchDistFactor && dy <= s.ensembleMatchDistFactor) {
                    pairs.append((hypot(dx, dy) - 0.5 * overlap, fi, hi))
                }
            }
        }
        pairs.sort { $0.distance < $1.distance }
        var usedFact = Set<Int>(), usedHyb = Set<Int>(), result: [SceneCell] = []
        func logit(_ p: Double) -> Double {
            let clamped = min(0.999, max(0.001, p))
            return log(clamped / (1 - clamped))
        }
        let wf = s.ensembleWFact, wh = 1 - wf
        for (_, fi, hi) in pairs where !usedFact.contains(fi) && !usedHyb.contains(hi) {
            usedFact.insert(fi)
            usedHyb.insert(hi)
            var cell = factorized[fi]
            let verifier = hybrid[hi]
            cell.score = wf * cell.score + wh * verifier.score
            guard cell.score >= s.ensembleMatchedThr else { continue }
            cell.bitProbs = zip(cell.bitProbs, verifier.bitProbs).map { f, h in
                let x = wf * logit(f) + wh * logit(h)
                if x >= 0 { return 1 / (1 + exp(-x)) }
                let z = exp(x)
                return z / (1 + z)
            }
            cell.mask = mask(cell.bitProbs)
            cell.borderDist = max(cell.borderDist, verifier.borderDist)
            result.append(cell)
        }
        for (i, cell) in factorized.enumerated() where !usedFact.contains(i) && cell.score >= s.ensembleFactSoloThr {
            result.append(cell)
        }
        for (i, cell) in hybrid.enumerated() where !usedHyb.contains(i) && cell.score >= s.ensembleHybSoloThr {
            result.append(cell)
        }
        return result
    }
}
