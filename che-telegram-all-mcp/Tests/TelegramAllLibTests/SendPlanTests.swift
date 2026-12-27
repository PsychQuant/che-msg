import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import TelegramAllLib

/// The send plan of `send_document` / `send_photo` (PsychQuant/che-msg#116):
/// images only for `send_photo`, photos outside TDLib's compressed-photo
/// limits sent as files, groups of at most ten, caption on the first file.
final class SendPlanTests: XCTestCase {
    private var dir: String!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("send-plan-\(UUID().uuidString)").path
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(atPath: dir)
    }

    private func file(_ name: String, bytes: Int64 = 1_000) -> CheckedFile {
        CheckedFile(path: dir + "/" + name, resolvedPath: dir + "/" + name, byteCount: bytes)
    }

    private func writePNG(_ name: String, width: Int, height: Int) throws -> String {
        let path = dir + "/" + name
        let context = try XCTUnwrap(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let image = try XCTUnwrap(context.makeImage())
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(
            URL(fileURLWithPath: path) as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return path
    }

    private func writePDF(_ name: String) throws -> String {
        let path = dir + "/" + name
        var box = CGRect(x: 0, y: 0, width: 200, height: 100)
        let context = try XCTUnwrap(CGContext(URL(fileURLWithPath: path) as CFURL, mediaBox: &box, nil))
        context.beginPDFPage(nil)
        context.fill(CGRect(x: 10, y: 10, width: 50, height: 50))
        context.endPDFPage()
        context.closePDF()
        return path
    }

    private func checked(_ path: String) -> CheckedFile {
        let size = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? NSNumber)??.int64Value ?? 0
        return CheckedFile(path: path, resolvedPath: path, byteCount: size)
    }

    // MARK: - send_photo accepts only images

    // spec-example: telegram-file-sending / Non-image entry stops send_photo
    func testNonImageEntryStopsSendPhoto() throws {
        let png = try writePNG("a.png", width: 4, height: 3)
        let pdf = try writePDF("b.pdf")
        XCTAssertEqual(ImageProbe.dimensions(atPath: png), ImageInfo(width: 4, height: 3))
        XCTAssertThrowsError(try SendPlan.build(
            [checked(png), checked(pdf)], kind: .photo(compress: true), caption: nil, replyTo: nil
        )) { error in
            XCTAssertEqual(error as? SendFileCheckError, SendFileCheckError(path: pdf, reason: .notAnImage))
        }
    }

    /// ImageIO gives the size of a file cut off after its header, and an empty thumbnail instead of
    /// an error (PsychQuant/che-msg#205).
    // spectra-scenario: telegram-file-sending / A damaged image refuses the call / images cut off and images without a visible pixel
    func testADamagedImageRefusesTheCall() throws {
        func image(_ width: Int, _ height: Int, _ info: CGImageAlphaInfo, gray: Bool = false, noise: Bool = false) throws -> CGImage {
            let context = try XCTUnwrap(CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: gray ? CGColorSpaceCreateDeviceGray() : CGColorSpaceCreateDeviceRGB(), bitmapInfo: info.rawValue))
            if noise, let data = context.data {
                let words = data.assumingMemoryBound(to: UInt32.self)
                var value: UInt32 = 1
                for index in 0..<(context.bytesPerRow / 4 * height) {
                    value = value &* 1_664_525 &+ 1_013_904_223
                    words[index] = value
                }
            }
            return try XCTUnwrap(context.makeImage())
        }
        func encode(_ image: CGImage, _ type: UTType) throws -> Data {
            let data = NSMutableData()
            let destination = try XCTUnwrap(CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil))
            CGImageDestinationAddImage(destination, image, nil)
            XCTAssertTrue(CGImageDestinationFinalize(destination))
            return data as Data
        }
        let good = checked(try writePNG("good.png", width: 4, height: 3))
        let picture = try image(400, 300, .noneSkipLast, noise: true)
        let rows: [(name: String, data: Data, accepted: Bool)] = [
            ("cut.png", try encode(picture, .png).prefix(430), false),
            ("cut.jpg", try encode(picture, .jpeg).prefix(700), false),
            ("cut.heic", try encode(picture, .heic).prefix(700), false),
            ("whole.jpg", try encode(picture, .jpeg), true),
            ("whole.heic", try encode(picture, .heic), true),
            ("transparent.png", try encode(try image(300, 200, .premultipliedLast), .png), true),
            ("black.png", try encode(try image(300, 200, .none, gray: true), .png), true),
            ("large.png", try encode(try image(9_000, 6_000, .noneSkipLast), .png), true),
        ]
        for row in rows {
            let path = dir + "/" + row.name
            try row.data.write(to: URL(fileURLWithPath: path))
            let source = try XCTUnwrap(CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil))
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
            XCTAssertNotNil(properties?[kCGImagePropertyPixelWidth], "\(row.name): its header must be readable")
            for compress in [true, false] {
                func build() throws -> [SendGroup] {
                    try SendPlan.build([good, checked(path)], kind: .photo(compress: compress), caption: nil, replyTo: nil)
                }
                if row.accepted {
                    XCTAssertNoThrow(try build(), row.name)
                } else {
                    XCTAssertThrowsError(try build(), row.name) { error in
                        XCTAssertEqual(error as? SendFileCheckError, SendFileCheckError(path: path, reason: .notAnImage))
                    }
                }
            }
        }
    }

    /// A small file can hold a picture that takes gigabytes once decoded.
    func testALargePictureWithoutAVisiblePixelIsNotDecodedInFull() throws {
        func blank(_ name: String, _ width: Int, _ height: Int) throws -> String {
            let context = try XCTUnwrap(CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
            let path = dir + "/" + name
            let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(
                URL(fileURLWithPath: path) as CFURL, UTType.png.identifier as CFString, 1, nil))
            CGImageDestinationAddImage(destination, try XCTUnwrap(context.makeImage()), nil)
            XCTAssertTrue(CGImageDestinationFinalize(destination))
            return path
        }
        XCTAssertNotNil(ImageProbe.dimensions(atPath: try blank("small.png", 5_000, 4_000)))
        XCTAssertNil(ImageProbe.dimensions(atPath: try blank("large.png", 8_000, 7_000)))
    }

    func testSendDocumentDoesNotProbe() throws {
        let groups = try SendPlan.build([file("x.pdf")], kind: .document, caption: nil, replyTo: nil,
                                        probe: { _ in XCTFail("probed"); return nil })
        XCTAssertEqual(groups.map(\.form), [.document])
    }

    // MARK: - Photos outside the compressed-photo limits are sent as files

    // spec-example: telegram-file-sending / Photo send form follows the limits
    func testPhotoSendFormFollowsTheLimits() {
        let mb: Int64 = 1_048_576
        let rows: [(Int64, Int, Int, Bool, SentForm, PhotoFallbackReason?)] = [
            (2 * mb, 4000, 3000, true, .photo, nil),
            (11 * mb, 4000, 3000, true, .document, .size),
            (2 * mb, 6000, 5000, true, .document, .dimensions),
            (1 * mb, 4200, 200, true, .document, .aspectRatio),
            (2 * mb, 4000, 3000, false, .document, nil),
        ]
        for (bytes, width, height, compress, form, reason) in rows {
            let result = SendPlan.photoForm(byteCount: bytes, width: width, height: height, compress: compress)
            XCTAssertEqual(result.form, form, "\(bytes) \(width)×\(height) \(compress)")
            XCTAssertEqual(result.fallbackReason, reason, "\(bytes) \(width)×\(height) \(compress)")
        }
    }

    func testPhotoLimitsAreInclusive() {
        XCTAssertEqual(SendPlan.photoForm(byteCount: 10_485_760, width: 5000, height: 5000, compress: true).form, .photo)
        XCTAssertEqual(SendPlan.photoForm(byteCount: 10_485_761, width: 10, height: 10, compress: true).fallbackReason, .size)
        XCTAssertEqual(SendPlan.photoForm(byteCount: 10, width: 4000, height: 200, compress: true).form, .photo)
        XCTAssertEqual(SendPlan.photoForm(byteCount: 10, width: 4001, height: 200, compress: true).fallbackReason, .aspectRatio)
    }

    // MARK: - Files are sent in groups of at most ten

    // spectra-scenario: telegram-file-sending / Twelve documents are sent as two albums / Twelve documents make groups of ten and two
    func testTwelveDocumentsMakeGroupsOfTenAndTwo() throws {
        let names = (1...12).map { "d\($0)" }
        let groups = try SendPlan.build(names.map { file($0) }, kind: .document, caption: "報告", replyTo: 77)
        XCTAssertEqual(groups.map { $0.files.map { ($0.path as NSString).lastPathComponent } },
                       [Array(names[0..<10]), ["d11", "d12"]])
        XCTAssertEqual(groups.flatMap(\.files).map(\.caption), ["報告"] + Array(repeating: nil, count: 11))
        XCTAssertEqual(groups.map(\.replyToMessageId), [77, nil])
    }

    // spectra-scenario: telegram-file-sending / Twelve documents are sent as two albums / A fallback photo splits the photo run
    func testAFallbackPhotoSplitsThePhotoRun() throws {
        let sizes: [String: Int64] = ["p1": 1_000, "p2": 1_000, "big": 11 * 1_048_576, "p4": 1_000]
        let files = ["p1", "p2", "big", "p4"].map { file($0, bytes: sizes[$0]!) }
        let groups = try SendPlan.build(files, kind: .photo(compress: true), caption: "c", replyTo: nil,
                                        probe: { _ in ImageInfo(width: 800, height: 600) })
        XCTAssertEqual(groups.map(\.form), [.photo, .document, .photo])
        XCTAssertEqual(groups.map { $0.files.map { ($0.path as NSString).lastPathComponent } }, [["p1", "p2"], ["big"], ["p4"]])
        XCTAssertEqual(groups[1].files.first?.fallbackReason, .size)
        XCTAssertEqual(groups.flatMap(\.files).map(\.caption), ["c", nil, nil, nil])
        XCTAssertEqual(groups.flatMap(\.files).map(\.index), [0, 1, 2, 3])
    }

    func testAnEmptyCaptionIsNoCaption() throws {
        let groups = try SendPlan.build([file("a")], kind: .document, caption: "", replyTo: nil)
        XCTAssertNil(groups[0].files[0].caption)
    }
}
