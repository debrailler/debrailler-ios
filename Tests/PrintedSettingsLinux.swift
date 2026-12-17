#if os(Linux)
import CBraille
import Foundation

// swiftc doesn't synthesize SwiftPM's resource accessor. Stage the actual
// package resource beside this test executable and exercise the real loader.
extension Bundle {
    static var module: Bundle { .main }
}

@main
struct PrintedSettingsLinux {
    static func main() throws {
        let settings = try ReaderSettings.load()
        let doc = settings.document
        precondition(doc.supports(tileSize: 1024, mapSize: 256, heads: 9))
        precondition(!doc.supports(tileSize: 1024, mapSize: 128, heads: 9))
        precondition(!doc.supports(tileSize: 1024, mapSize: 256, heads: 8))
        precondition(!doc.supports(tileSize: 256, mapSize: 64, heads: 9))
        let raw = try ReaderSettings.json()
        let lockData = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
        let lock = try JSONSerialization.jsonObject(with: lockData) as! [String: Any]
        let frozen = lock["printed_model"] as! [String: Any]
        precondition(frozen["checkpoint_sha256"] as? String == settings.printedModel.checkpointSha256)
        func reject(_ invalid: String) throws {
            precondition(invalid != raw)
            do {
                _ = try ReaderSettings.load(data: Data(invalid.utf8))
                fatalError("accepted invalid settings")
            } catch {}
        }
        try reject(raw.replacingOccurrences(of: "\"blend_band\": 0.22", with: "\"blend_band\": 0"))
        try reject(raw.replacingOccurrences(of: "\"strips\": 8", with: "\"strips\": 1"))
        try reject(raw.replacingOccurrences(of: "\"max_pitch_px\": 120.0", with: "\"max_pitch_px\": 2.0"))
        try reject(raw.replacingOccurrences(of: "\"bit_power\": 2", with: "\"bit_power\": 3"))
        try reject(raw.replacingOccurrences(of: "\"dedup\":", with: "\"missing\":"))
        try checkBridge(settings: raw)
        print("Swift settings, tile contract and native reader callbacks passed")
    }

    static func checkBridge(settings: String) throws {
        let pixels = [UInt8](repeating: 255, count: 128 * 129 * 4)
        for side in [DB_SIDE_UNKNOWN, DB_SIDE_SINGLE, DB_SIDE_DOUBLE] {
            var progress: [Double] = []
            var calls = 0
            let bridge = PrintedReaderBridge(predict: { rgb, output in
                calls += 1
                precondition(rgb[0] == 255 || rgb[0] == 114)
                let count = Int(DB_MAP_HEADS * DB_TILE_MAP_SIZE * DB_TILE_MAP_SIZE)
                output.update(repeating: 0, count: count)
                return 0
            }, progress: { progress.append($0) })
            let response = bridge.read(pixels: pixels, width: 128, height: 129, side: Int32(side),
                                       fullSheet: false, settings: settings)
            defer { db_printed_text_free(response.text) }
            precondition(response.status == DB_OK && calls > 1)
            precondition(!progress.isEmpty && progress == progress.sorted())
            let data = Data(String(cString: response.text!).utf8)
            let page = try JSONSerialization.jsonObject(with: data) as! [String: Any]
            precondition((page["lines"] as? [String]) == [])
            precondition(page["width"] as? Int == 128 && page["height"] as? Int == 129)
        }
        precondition(PageOrientation.automatic.rawValue == Int32(DB_ORIENTATION_AUTO))
        for direction in PageOrientation.allCases {
            let bridge = PrintedReaderBridge(predict: { _, output in
                output.update(repeating: 0, count: Int(DB_MAP_HEADS * DB_TILE_MAP_SIZE * DB_TILE_MAP_SIZE))
                return 0
            }, progress: { _ in })
            let response = bridge.read(pixels: pixels, width: 128, height: 129, side: Int32(DB_SIDE_UNKNOWN),
                                       fullSheet: false, settings: settings, orientation: direction)
            defer { db_printed_text_free(response.text) }
            precondition(response.status == DB_OK)
            let data = Data(String(cString: response.text!).utf8)
            let page = try JSONSerialization.jsonObject(with: data) as! [String: Any]
            precondition(page["quarterTurns"] as? Int == max(0, Int(direction.rawValue)))
            precondition(page["width"] as? Int == 128 && page["height"] as? Int == 129)
        }
        var interrupted = 0
        let failing = PrintedReaderBridge(predict: { _, _ in
            interrupted += 1
            return 1
        }, progress: { _ in })
        let failure = failing.read(pixels: pixels, width: 128, height: 129, side: Int32(DB_SIDE_UNKNOWN),
                                   fullSheet: false, settings: settings)
        defer { db_printed_text_free(failure.text) }
        precondition(interrupted == 1 && failure.status != DB_OK && failure.text != nil)
    }
}
#endif
