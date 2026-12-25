import Foundation

public struct Clip: Identifiable, Equatable, Sendable {
    public let id: Int64
    public let text: String
    public let sourceBundleID: String?
    public let sourceName: String?
    public let date: Date
    public let pinned: Bool
    /// Name given by the user.
    public let name: String?
    /// Paths, if the clip is a copy of files. Its `text` then has one path per line.
    public let files: [String]
    /// Size in pixels if the clip is an image. Its `text` is then empty.
    public let imageSize: ImageSize?

    public struct ImageSize: Equatable, Sendable {
        public let width: Int
        public let height: Int
    }

    /// First non-empty line, shortened so that huge clips stay cheap to draw.
    public var title: String {
        if let name { return name }
        if !files.isEmpty {
            let names = files.prefix(5).map { ($0 as NSString).lastPathComponent }.joined(separator: ", ")
            return files.count == 1 ? names : tr("\(files.count) files: \(names)", "\(files.count) archivos: \(names)")
        }
        if let imageSize { return tr("Image \(imageSize.width) × \(imageSize.height)", "Imagen \(imageSize.width) × \(imageSize.height)") }
        let head = text.prefix(2_000)
        let line = head.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty }
        return String((line ?? "").prefix(200))
    }
}

/// What was read from the pasteboard, before it is stored.
public struct CapturedClip: Codable, Equatable, Sendable {
    public var text: String
    public var rtf: Data?
    public var html: Data?
    public var image: CapturedImage?
    public var files: [String]
    public var sourceBundleID: String?
    public var sourceName: String?

    public init(text: String, rtf: Data? = nil, html: Data? = nil, image: CapturedImage? = nil, files: [String] = [],
                sourceBundleID: String? = nil, sourceName: String? = nil) {
        self.text = text
        self.rtf = rtf
        self.html = html
        self.image = image
        self.files = files
        self.sourceBundleID = sourceBundleID
        self.sourceName = sourceName
    }
}

public enum ClipSearch {
    /// Every word must appear; case and accents are ignored.
    public static func filter(_ clips: [Clip], query: String) -> [Clip] {
        let words = query.split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return clips }
        return clips.filter { clip in
            words.allSatisfy {
                clip.text.localizedStandardContains($0)
                    || ((clip.name != nil || clip.imageSize != nil) && clip.title.localizedStandardContains($0))
                    || (clip.sourceName?.localizedStandardContains($0) ?? false)
            }
        }
    }
}
