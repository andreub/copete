import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// An image ready to be stored: PNG data, a small thumbnail and its size in pixels.
public struct CapturedImage: Codable, Equatable, Sendable {
    public let png: Data
    public let thumbnail: Data
    public let width: Int
    public let height: Int

    /// Bigger images (as PNG) are not recorded.
    public static let maximumBytes = 20_000_000

    /// Accepts any format that macOS can read. Returns nil if it is not a valid image or is too big.
    public init?(data: Data) {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let type = CGImageSourceGetType(source) as String?,
              let small = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: 256,
              ] as CFDictionary),
              let thumbnail = Self.encode(small)
        else { return nil }

        if type == UTType.png.identifier {
            guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  let width = properties[kCGImagePropertyPixelWidth] as? Int,
                  let height = properties[kCGImagePropertyPixelHeight] as? Int else { return nil }
            (png, self.width, self.height) = (data, width, height)
        } else {
            guard let full = CGImageSourceCreateImageAtIndex(source, 0, nil),
                  let encoded = Self.encode(full) else { return nil }
            (png, width, height) = (encoded, full.width, full.height)
        }
        guard png.count <= Self.maximumBytes else { return nil }
        self.thumbnail = thumbnail
    }

    var hash: String { Self.hash(of: png) }

    static func hash(of png: Data) -> String {
        SHA256.hash(data: png).map { String(format: "%02x", $0) }.joined()
    }

    private static func encode(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }
}
