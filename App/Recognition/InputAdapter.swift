import CBraille
import CoreGraphics
import Foundation
import ImageIO

enum InputAdapter {
    static func validate(width: Int, height: Int) throws {
        guard width > 0, height > 0 else { throw RecognitionError.invalidImage }
        guard db_valid_source_size(width, height) != 0 else {
            throw RecognitionError.imageTooLarge
        }
    }

    /// ImageIO applies all eight EXIF transforms, including mirrored orientations, at original resolution.
    static func orientedImage(from data: Data) throws -> CGImage {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int else {
            throw RecognitionError.invalidImage
        }
        try validate(width: width, height: height)
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(width, height),
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw RecognitionError.invalidImage
        }
        return image
    }

    /// Top-left row first, explicit sRGB channels. Composite transparency over white paper.
    static func rgba(_ image: CGImage, width: Int, height: Int) throws -> [UInt8] {
        try validate(width: width, height: height)
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        try bytes.withUnsafeMutableBytes { buffer in
            let format = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(data: buffer.baseAddress, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                                          bitmapInfo: format) else { throw RecognitionError.invalidImage }
            let bounds = CGRect(x: 0, y: 0, width: width, height: height)
            context.setFillColor(gray: 1, alpha: 1)
            context.fill(bounds)
            context.interpolationQuality = .high
            context.draw(image, in: bounds)
        }
        return bytes
    }
}
