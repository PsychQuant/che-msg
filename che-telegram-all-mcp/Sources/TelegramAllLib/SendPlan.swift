import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Pixel size of an image file.
public struct ImageInfo: Equatable, Sendable {
    public let width: Int
    public let height: Int

    public init(width: Int, height: Int) {
        self.width = width
        self.height = height
    }
}

/// Reads an image's pixel size, and whether it can be decoded, with ImageIO.
public enum ImageProbe {
    private static let maxFullDecodePixels = 50_000_000

    /// The pixel size of the first image in `path`, or nil when the file's
    /// type does not conform to `public.image` (ImageIO also renders PDF),
    /// no image can be read, a side is zero, or nothing of the picture can be
    /// decoded, for example because the file was cut off after its header.
    public static func dimensions(atPath path: String) -> ImageInfo? {
        guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
              let typeIdentifier = CGImageSourceGetType(source) as String?,
              UTType(typeIdentifier)?.conforms(to: .image) == true,
              CGImageSourceGetCount(source) > 0,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
              let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
              width > 0, height > 0, isDecodable(source, width: width, height: height)
        else { return nil }
        return ImageInfo(width: width, height: height)
    }

    /// Whether ImageIO decodes anything of the first image (#205). For a picture it cannot decode it
    /// still gives a thumbnail, without data or empty. A wholly transparent or black picture can give an
    /// empty one too, and only the full picture tells them apart. That can take gigabytes, also from a
    /// small file, so above `maxFullDecodePixels` such a picture counts as one that cannot be decoded.
    private static func isDecodable(_ source: CGImageSource, width: Int, height: Int) -> Bool {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,   // not the one stored in the file
            kCGImageSourceThumbnailMaxPixelSize: 64,
        ]
        let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        if let data = thumbnail?.dataProvider?.data as Data?, data.contains(where: { $0 != 0 }) { return true }
        guard width <= maxFullDecodePixels / height else { return false }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)?.dataProvider?.data != nil
    }
}

/// What the caller asked for: files as they are, or photos (compressed by
/// Telegram unless `compress` is false).
public enum SendKind: Equatable, Sendable {
    case document
    case photo(compress: Bool)
}

/// How a file is actually sent.
public enum SentForm: String, Equatable, Sendable {
    case photo
    case document
}

/// Why an image given to `send_photo` was sent as a file.
public enum PhotoFallbackReason: String, Equatable, Sendable {
    case size
    case dimensions
    case aspectRatio = "aspect_ratio"
}

/// One file of the plan. `index` is its position in the call's `paths`.
public struct PlannedFile: Equatable, Sendable {
    public let index: Int
    public let path: String
    public let resolvedPath: String
    public let form: SentForm
    public let image: ImageInfo?
    public let caption: String?
    public let fallbackReason: PhotoFallbackReason?
}

/// Files sent together: one message for a single file, an album for 2 to 10.
public struct SendGroup: Equatable, Sendable {
    public let form: SentForm
    public let files: [PlannedFile]
    public let replyToMessageId: Int64?
}

/// Turns checked files into the groups a call sends (#116): input order,
/// runs of one form split into groups of at most ten, caption on the first
/// file of the first group, `reply_to_message_id` on the first group.
public enum SendPlan {
    public static let maxGroupSize = 10
    /// TDLib's limits for a compressed photo (`InputMessagePhoto`).
    public static let photoMaxBytes: Int64 = 10_485_760
    public static let photoMaxSideSum = 10_000
    public static let photoMaxAspectRatio = 20

    /// How an image is sent: as a photo when `compress` and within TDLib's
    /// limits, otherwise as a file; the first limit exceeded, in the order
    /// size, dimensions, aspect ratio, is the reason. With `compress` false
    /// there is no reason.
    public static func photoForm(byteCount: Int64, width: Int, height: Int, compress: Bool)
        -> (form: SentForm, fallbackReason: PhotoFallbackReason?) {
        guard compress else { return (.document, nil) }
        if byteCount > photoMaxBytes { return (.document, .size) }
        if width + height > photoMaxSideSum { return (.document, .dimensions) }
        if max(width, height) > photoMaxAspectRatio * min(width, height) { return (.document, .aspectRatio) }
        return (.photo, nil)
    }

    /// The groups for `files`. For `.photo`, every file is probed first and
    /// the first that is not an image refuses the whole call.
    public static func build(
        _ files: [CheckedFile],
        kind: SendKind,
        caption: String?,
        replyTo: Int64?,
        probe: (String) -> ImageInfo? = ImageProbe.dimensions(atPath:)
    ) throws -> [SendGroup] {
        let caption = (caption?.isEmpty ?? true) ? nil : caption
        let planned: [PlannedFile] = try files.enumerated().map { index, file in
            let first = index == 0 ? caption : nil
            guard case .photo(let compress) = kind else {
                return PlannedFile(index: index, path: file.path, resolvedPath: file.resolvedPath,
                                   form: .document, image: nil, caption: first, fallbackReason: nil)
            }
            guard let image = probe(file.resolvedPath) else {
                throw SendFileCheckError(path: file.path, reason: .notAnImage)
            }
            let form = photoForm(byteCount: file.byteCount, width: image.width, height: image.height, compress: compress)
            return PlannedFile(index: index, path: file.path, resolvedPath: file.resolvedPath,
                               form: form.form, image: image, caption: first, fallbackReason: form.fallbackReason)
        }
        var groups: [SendGroup] = []
        var run: [PlannedFile] = []
        func flush() {
            var rest = run[...]
            while !rest.isEmpty {
                let chunk = Array(rest.prefix(maxGroupSize))
                rest = rest.dropFirst(maxGroupSize)
                groups.append(SendGroup(form: chunk[0].form, files: chunk,
                                        replyToMessageId: groups.isEmpty ? replyTo : nil))
            }
            run = []
        }
        for file in planned {
            if let last = run.last, last.form != file.form { flush() }
            run.append(file)
        }
        flush()
        return groups
    }
}
