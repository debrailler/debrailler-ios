import NaturalSceneCore
import PageRectification
import XCTest

final class TranscriptTests: XCTestCase {
    private func cell(_ x: Double, _ y: Double, _ mask: Int, _ score: Double = 0.9) -> SceneCell {
        SceneCell(
            x0: x - 12, y0: y - 18, x1: x + 12, y1: y + 18, mask: mask, score: score,
            bitProbs: (0..<6).map { mask & (1 << $0) != 0 ? 0.95 : 0.05 })
    }
    private func settings() throws -> NaturalSceneSettings { try .load(json: Data(ReaderSettings.json().utf8)) }

    func testShiftedColumnRunsSnapToVerifiedLatticeAndPreserveCapital() throws {
        // Python test_fix1b_snap_shifted_right_cells_fixes_ball_and_keeps_true_capital.
        let masks = [30, 19, 17, 8, 56, 56, 32, 19]
        let xs: [Double] = [40, 80, 120, 186, 226, 266, 360, 400]
        let result = NaturalTranscript.decodeScene(
            [zip(xs, masks).map { cell($0, 28, $1) }], settings: try settings())
        XCTAssertEqual(result.text, "⠞⠓⠑ ⠁⠇⠇ ⠠⠓")
        XCTAssertEqual(result.cells.map(\.mask), [30, 19, 17, 1, 7, 7, 32, 19])
        XCTAssertEqual(result.positions.map(\.col), [0, 1, 2, 4, 5, 6, 8, 9])
        XCTAssertEqual(result.cells[3].cx, 200, accuracy: 1e-8)
        XCTAssertEqual(result.cells[3].bitProbs, [0.95, 0.05, 0.05, 0.05, 0.05, 0.05])
    }

    func testTwinCompetingInterpretationsPreferAlignment() throws {
        let row = [
            cell(100, 28, 30), cell(140, 28, 19), cell(166, 28, 56, 0.68),
            cell(180, 28, 7, 0.58), cell(220, 28, 21),
        ]
        let result = NaturalTranscript.decodeCrop(row, settings: try settings())
        XCTAssertEqual(result.cells.map(\.mask), [30, 19, 7, 21])
    }

    func testFragmentOrderDerotationGlobalDuplicatesAndSingletonGate() throws {
        let row = (0..<6).map { index -> SceneCell in
            let x = 40 + 36 * Double(index)
            return cell(x, 100 + 0.14 * x, [1, 7, 7, 27, 17, 29][index])
        }
        var duplicate = row[2]
        duplicate.score = 0.7
        duplicate.mask = 63
        let result = NaturalTranscript.decodeScene(
            [
                Array(row[3...]), [cell(600, 600, 8, 0.44)],
                [cell(200, 300, 11)], Array(row[..<3]), [duplicate],
            ], settings: try settings())
        XCTAssertEqual(result.text, "⠁⠇⠇⠛⠑⠝\n⠋")
        XCTAssertEqual(result.positions.map(\.line), [0, 0, 0, 0, 0, 0, 1])
        XCTAssertEqual(result.positions.map(\.col), [0, 1, 2, 3, 4, 5, 0])
    }

    func testEmptyInvalidAndWeakSingletonsAbstain() throws {
        let s = try settings()
        for cells in [[], [cell(40, 28, 0), cell(80, 28, 64)], [cell(40, 28, 33, 0.4499)]] {
            XCTAssertEqual(NaturalTranscript.decodeScene([cells], settings: s).text, "")
            XCTAssertEqual(NaturalTranscript.decodeCrop(cells, settings: s).text, "")
        }
        XCTAssertEqual(NaturalTranscript.decodeScene([[cell(40, 28, 33, 0.45)]], settings: s).text, "⠡")
    }
}
