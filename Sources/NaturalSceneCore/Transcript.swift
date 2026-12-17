import Foundation

/// Kept cells are in reading order. Positions refer to the raw transcript, including word spaces.
public struct SceneTranscript: Sendable {
    public let text: String
    public let cells: [SceneCell]
    public let positions: [(line: Int, col: Int)]
}

/// The shipped v3.5 decoder. All input boxes use original image coordinates.
public enum NaturalTranscript {
    public static func decodeScene(_ regions: [[SceneCell]], settings: NaturalSceneSettings) -> SceneTranscript {
        let candidates = regions.enumerated().flatMap { region, cells in
            cells.filter { (1...63).contains($0.mask) }.map { (region, $0) }
        }.sorted { a, b in
            if a.1.score != b.1.score { return a.1.score > b.1.score }
            return min(a.1.borderDist, settings.stage2.borderMarginPx)
                > min(b.1.borderDist, settings.stage2.borderMarginPx)
        }
        var kept: [SceneCell] = []
        var groups: [[SceneCell]] = []
        var groupIndex: [Int: Int] = [:]
        for (region, cell) in candidates {
            if kept.contains(where: { duplicate(cell, $0, settings) }) { continue }
            kept.append(cell)
            if let index = groupIndex[region] {
                groups[index].append(cell)
            } else {
                groupIndex[region] = groups.count
                groups.append([cell])
            }
        }
        groups.removeAll { $0.count == 1 && $0[0].score < settings.decode.singletonThr }
        let blocks = mergeAdjacent(groups, settings).map { cells -> Block in
            let refined = snapColumns(removeTwins(cells, settings), settings)
            return Block(cells: refined, rows: textRows(refined, settings))
        }.sorted { $0.midY < $1.midY }
        var bands: [[Block]] = []
        for block in blocks {
            if let i = bands.firstIndex(where: { band in
                abs(block.midY - mean(band.map(\.midY))) <= settings.decode.bandYTolHeights
                    * max(block.height, mean(band.map(\.height)))
            }) {
                bands[i].append(block)
            } else {
                bands.append([block])
            }
        }
        var rows: [[SceneCell?]] = []
        for band in bands {
            let ordered = band.sorted { $0.left < $1.left }
            if ordered.allSatisfy({ $0.rows.count == 1 }) {
                var line: [SceneCell?] = []
                for block in ordered {
                    if !line.isEmpty { line.append(nil) }
                    line += block.rows[0]
                }
                rows.append(line)
            } else {
                rows += ordered.flatMap(\.rows)
            }
        }
        return transcript(rows)
    }

    public static func decodeCrop(_ cells: [SceneCell], settings: NaturalSceneSettings) -> SceneTranscript {
        // Unlike the scene path, Python's crop decoder applies the singleton gate *after* removing twins.
        let valid = cells.filter { (1...63).contains($0.mask) }.sorted {
            if $0.score != $1.score { return $0.score > $1.score }
            return min($0.borderDist, settings.stage2.borderMarginPx)
                > min($1.borderDist, settings.stage2.borderMarginPx)
        }
        var kept: [SceneCell] = []
        for cell in valid where !kept.contains(where: { duplicate(cell, $0, settings) }) { kept.append(cell) }
        kept = removeTwins(kept, settings)
        guard kept.count != 1 || kept[0].score >= settings.decode.singletonThr else { return transcript([]) }
        return transcript(textRows(snapColumns(kept, settings), settings))
    }

    private static func transcript(_ rows: [[SceneCell?]]) -> SceneTranscript {
        var lines: [String] = []
        var cells: [SceneCell] = []
        var positions: [(Int, Int)] = []
        for (line, row) in rows.enumerated() {
            var text = ""
            for (col, cell) in row.enumerated() {
                if let cell {
                    text.unicodeScalars.append(UnicodeScalar(0x2800 + cell.mask)!)
                    cells.append(cell)
                    positions.append((line, col))
                } else {
                    text.append(" ")
                }
            }
            lines.append(text)
        }
        return SceneTranscript(text: lines.joined(separator: "\n"), cells: cells, positions: positions)
    }

    private struct Block {
        let midY, left, height: Double
        let rows: [[SceneCell?]]
        init(cells: [SceneCell], rows: [[SceneCell?]]) {
            self.rows = rows
            midY = median(cells.map(\.cy))
            left = cells.map(\.x0).min()!
            height = median(cells.map(\.height))
        }
    }
    private static func duplicate(_ a: SceneCell, _ b: SceneCell, _ s: NaturalSceneSettings) -> Bool {
        let factor = s.stage2.cellMatchDistFactor * 0.5
        return
            (abs(a.cx - b.cx) <= factor * (a.width + b.width) && abs(a.cy - b.cy) <= factor * (a.height + b.height))
            || a.iou(b) >= s.stage2.cellMatchIouThr
    }
    private struct Extent {
        let x0, y0, x1, y1, cellHeight: Double
        init(_ cells: [SceneCell]) {
            x0 = cells.map(\.x0).min()!
            x1 = cells.map(\.x1).max()!
            y0 = cells.map(\.y0).min()!
            y1 = cells.map(\.y1).max()!
            cellHeight = median(cells.map(\.height))
        }
        var height: Double { y1 - y0 }
        var area: Double { (x1 - x0) * height }
        func neighbors(_ b: Extent, _ s: NaturalSceneSettings) -> Bool {
            let hGap = max(x0, b.x0) - min(x1, b.x1)
            let overlapY = max(0, min(y1, b.y1) - max(y0, b.y0))
            let largerCell = max(cellHeight, b.cellHeight)
            return max(0, -hGap) * overlapY / max(1, min(area, b.area)) >= s.decode.regionOverlapAreaThr
                || (overlapY / max(1, min(height, b.height)) >= s.decode.regionAdjVOverlapThr
                    && hGap <= s.decode.regionAdjHGapHeights * largerCell
                    && largerCell / max(1, min(cellHeight, b.cellHeight)) <= s.stage1.maxHeightRatio)
        }
    }
    private static func mergeAdjacent(_ groups: [[SceneCell]], _ s: NaturalSceneSettings) -> [[SceneCell]] {
        var current = groups
        while current.count > 1 {
            var used = Set<Int>()
            var next: [[SceneCell]] = []
            for i in current.indices where !used.contains(i) {
                var cells = current[i]
                var extent = Extent(cells)
                for j in (i + 1)..<current.count where !used.contains(j) && extent.neighbors(Extent(current[j]), s)
                {
                    cells += current[j]
                    extent = Extent(cells)
                    used.insert(j)
                }
                next.append(cells)
            }
            if next.count == current.count { break }
            current = next
        }
        return current
    }

    private static func mean(_ values: [Double]) -> Double { values.reduce(0, +) / Double(values.count) }
    private static func quantile(_ values: [Double], _ q: Double) -> Double {
        let sorted = values.sorted()
        let p = q * Double(values.count - 1)
        let lo = sorted[Int(floor(p))]
        let hi = sorted[Int(ceil(p))]
        return lo + (p - floor(p)) * (hi - lo)
    }
    private static func median(_ values: [Double]) -> Double { quantile(values, 0.5) }
    private static func bothColumns(_ cell: SceneCell) -> Bool { cell.mask & 7 != 0 && cell.mask & 56 != 0 }
    private static func wrapped(_ phase: Double) -> Double { phase - floor(phase + 0.5) }

    /// Estimate page roll from the closest plausible right neighbor of each cell.
    private static func regionAngle(_ cells: [SceneCell], _ s: NaturalSceneSettings) -> Double {
        guard cells.count >= 3 else { return 0 }
        let w = median(cells.map(\.width))
        let h = median(cells.map(\.height))
        let limit = s.decode.tiltMaxSlope
        var slopes: [Double] = []
        for a in cells {
            var closest = Double.infinity
            var slope = 0.0
            for b in cells {
                let dx = b.cx - a.cx
                let dy = b.cy - a.cy
                if dx >= 0.6 * w, dx <= 2.8 * w, abs(dy) <= limit * dx + 0.35 * h, dx < closest {
                    closest = dx
                    slope = dy / dx
                }
            }
            if closest.isFinite, abs(slope) <= limit { slopes.append(slope) }
        }
        guard slopes.count >= 3 else { return 0 }
        let m = median(slopes)
        return abs(m) < s.decode.tiltMinSlope ? 0 : atan(m)
    }
    private struct Axis {
        let c, s: Double
        init(_ angle: Double) {
            c = cos(angle)
            s = sin(angle)
        }
        func u(_ p: SceneCell) -> Double { p.cx * c + p.cy * s }
        func v(_ p: SceneCell) -> Double { -p.cx * s + p.cy * c }
    }
    private static func lineAxis(_ row: [SceneCell]) -> Axis {
        var slopes: [Double] = []
        for i in row.indices {
            for b in row.dropFirst(i + 1) {
                let a = row[i]
                let dx = b.cx - a.cx
                if abs(dx) >= 0.5 * max(a.width, b.width, 4) { slopes.append((b.cy - a.cy) / dx) }
            }
        }
        return Axis(slopes.isEmpty ? 0 : atan(min(0.45, max(-0.45, median(slopes)))))
    }
    private static func pitch(_ us: [Double], width: Double) -> Double? {
        let steps = zip(us.dropFirst(), us).map(-).filter { $0 >= 0.95 * width && $0 <= 2.25 * width }
        return steps.isEmpty ? nil : median(steps)
    }
    private static func rows(_ cells: [SceneCell], axis: Axis, tolerance: Double) -> [[SceneCell]] {
        var rows: [[SceneCell]] = []
        var centers: [Double] = []
        for cell in cells.sorted(by: { axis.v($0) < axis.v($1) }) {
            let v = axis.v(cell)
            if let i = centers.firstIndex(where: { abs($0 - v) <= tolerance }) {
                rows[i].append(cell)
                centers[i] = mean(rows[i].map(axis.v))
            } else {
                rows.append([cell])
                centers.append(v)
            }
        }
        return centers.indices.sorted { centers[$0] < centers[$1] }.map { i in
            rows[i].sorted { axis.u($0) < axis.u($1) }
        }
    }
    private static func derotatedRows(_ cells: [SceneCell], _ s: NaturalSceneSettings) -> [[SceneCell]] {
        guard !cells.isEmpty else { return [] }
        return rows(
            cells, axis: Axis(regionAngle(cells, s)),
            tolerance: s.decode.rowYTolHeights * median(cells.map(\.height)))
    }
    private static func textRows(_ cells: [SceneCell], _ s: NaturalSceneSettings) -> [[SceneCell?]] {
        guard !cells.isEmpty else { return [] }
        let angle = regionAngle(cells, s)
        let axis = Axis(angle)
        // The flat path uses original CellBox edges. The rotated path uses PredCell's
        // 1-pixel minimum size when rebuilding boxes around transformed centers.
        func width(_ c: SceneCell) -> Double { angle == 0 ? max(0, c.x1 - c.x0) : c.width }
        let heights = cells.map { angle == 0 ? max(0, $0.y1 - $0.y0) : $0.height }.filter { $0 > 0 }
        let height = heights.isEmpty ? 1 : median(heights)
        let widths = cells.filter(bothColumns).map(width).filter { $0 > 0 }
        let nominal = widths.isEmpty ? 0.65 * height : median(widths)
        return rows(cells, axis: axis, tolerance: s.decode.rowYTolHeights * height).map { row in
            var result: [SceneCell?] = []
            var previousEnd: Double?
            for cell in row {
                let u = axis.u(cell)
                var l = angle == 0 ? cell.x0 : u - width(cell) / 2
                var r = angle == 0 ? cell.x1 : u + width(cell) / 2
                if cell.mask & 56 == 0 { r = max(r, l + nominal) }
                if cell.mask & 7 == 0 { l = min(l, r - nominal) }
                if let previousEnd, l - previousEnd > s.decode.spaceGapFactor * nominal { result.append(nil) }
                result.append(cell)
                previousEnd = r
            }
            return result
        }
    }

    private static func removeTwins(_ cells: [SceneCell], _ s: NaturalSceneSettings) -> [SceneCell] {
        guard cells.count >= 2 else { return cells }
        return derotatedRows(cells, s).flatMap { row -> [SceneCell] in
            guard row.count >= 2 else { return row }
            let both = row.filter(bothColumns)
            let axis = lineAxis(row)
            let us = row.map(axis.u)
            let p = pitch(us, width: median((both.isEmpty ? row : both).map(\.width)))
            let anchors = both.filter { $0.score >= s.decode.latticeAnchorMinScore }.map(axis.u)
            var drop = Set<Int>()
            for i in 0..<(row.count - 1) where !drop.contains(i) {
                let a = row[i]
                let b = row[i + 1]
                let du = us[i + 1] - us[i]
                guard a.mask & 7 == 0, b.mask & 56 == 0, a.mask >> 3 == b.mask, du > 0,
                    du <= s.decode.twinLrMaxDxWidths * (a.width + b.width) / 2,
                    abs(axis.v(a) - axis.v(b)) <= s.stage2.cellMatchDistFactor * (a.height + b.height) / 2
                else { continue }
                var keepA = a.score >= b.score
                if let p, p > 4 {
                    let mid = 0.5 * (us[i] + us[i + 1])
                    let near = anchors.filter { abs($0 - mid) <= s.decode.latticeAnchorReachPitch * p }
                    if !near.isEmpty {
                        let ea = median(near.map { abs(wrapped((us[i] - $0) / p)) })
                        let eb = median(near.map { abs(wrapped((us[i + 1] - $0) / p)) })
                        if abs(ea - eb) >= s.decode.twinLrPhaseMargin { keepA = ea < eb }
                    }
                }
                drop.insert(keepA ? i + 1 : i)
            }
            return row.indices.filter { !drop.contains($0) }.map { row[$0] }
        }
    }
    private struct Lattice {
        let pitch, origin, error: Double
        init(_ anchors: [Double], _ initial: Double) {
            var best = (p: initial, u: 0.0, e: 1.0)
            for i in 0...24 {
                let p = initial * (0.94 + Double(i) * ((1.06 - 0.94) / 24))
                let angles = anchors.map { 2 * .pi * ($0 / p) }
                let u = atan2(mean(angles.map(sin)), mean(angles.map(cos))) / (2 * .pi) * p
                let e = quantile(anchors.map { abs(wrapped(($0 - u) / p)) }, 0.75)
                if e < best.e { best = (p, u, e) }
            }
            pitch = best.p
            origin = best.u
            error = best.e
        }
    }
    private static func snapColumns(_ cells: [SceneCell], _ s: NaturalSceneSettings) -> [SceneCell] {
        guard cells.count >= 3 else { return cells }
        return derotatedRows(cells, s).flatMap { row -> [SceneCell] in
            let anchors = row.indices.filter {
                bothColumns(row[$0]) && row[$0].score >= s.decode.latticeAnchorMinScore
            }
            guard row.count >= 3, anchors.count >= 2 else { return row }
            let axis = lineAxis(row)
            let us = row.map(axis.u)
            guard let p = pitch(us, width: median(anchors.map { row[$0].width })), p > 4 else { return row }
            let global = Lattice(anchors.map { us[$0] }, p)
            var result = row
            var start = 0
            while start < row.count {
                var end = start + 1
                while end < row.count, us[end] - us[end - 1] <= s.decode.latticeWordGapPitch * p { end += 1 }
                defer { start = end }
                let local = anchors.filter { (start..<end).contains($0) }
                let fit = local.count >= 2 ? Lattice(local.map { us[$0] }, p) : global
                guard fit.error <= s.decode.latticeMaxAnchorErr, !local.isEmpty || anchors.count >= 3 else {
                    continue
                }
                let origin = local.count == 1 ? us[local[0]] : fit.origin
                for i in start..<end where row[i].mask & 7 == 0 {
                    if local.count == 1, abs(us[i] - origin) > s.decode.latticeAnchorReachPitch * fit.pitch {
                        continue
                    }
                    let residual = wrapped((us[i] - origin) / fit.pitch)
                    if residual <= -s.decode.columnShiftThr {
                        let shift = -residual * fit.pitch
                        var c = row[i].offset(x: shift * axis.c, y: shift * axis.s)
                        c.mask >>= 3
                        c.bitProbs = Array(c.bitProbs[3..<6]) + c.bitProbs[0..<3]
                        result[i] = c
                    }
                }
            }
            return result
        }
    }
}
