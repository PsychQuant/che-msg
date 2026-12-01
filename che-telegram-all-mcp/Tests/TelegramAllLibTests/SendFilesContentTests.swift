import TDLibKit
import XCTest
@testable import TelegramAllLib

/// What `sendFiles` hands TDLib for each planned file (PsychQuant/che-msg#116):
/// the checked path, the caption only where the plan put it, a photo's pixel
/// size, and documents sent as files without content-type detection.
final class SendFilesContentTests: XCTestCase {
    private func planned(_ form: SentForm, caption: String?, image: ImageInfo?) -> PlannedFile {
        PlannedFile(index: 0, path: "/given/a.png", resolvedPath: "/real/a.png", form: form,
                    image: image, caption: caption, fallbackReason: nil)
    }

    func testAPhotoCarriesItsSizeCaptionAndCheckedPath() {
        let content = TDLibClient.inputContent(planned(.photo, caption: "報告", image: ImageInfo(width: 800, height: 600)))
        guard case .inputMessagePhoto(let photo) = content else { return XCTFail("\(content)") }
        XCTAssertEqual(photo.width, 800)
        XCTAssertEqual(photo.height, 600)
        XCTAssertEqual(photo.caption?.text, "報告")
        XCTAssertEqual(photo.photo, .inputFileLocal(InputFileLocal(path: "/real/a.png")))
        XCTAssertFalse(photo.showCaptionAboveMedia)
    }

    func testADocumentIsSentAsAFileWithoutCaptionWhenThePlanHasNone() {
        let content = TDLibClient.inputContent(planned(.document, caption: nil, image: nil))
        guard case .inputMessageDocument(let document) = content else { return XCTFail("\(content)") }
        XCTAssertTrue(document.disableContentTypeDetection)
        XCTAssertNil(document.caption)
        XCTAssertEqual(document.document, .inputFileLocal(InputFileLocal(path: "/real/a.png")))
    }

    func testAMessageAlreadySentOrFailedNeedsNoWait() {
        XCTAssertEqual(TDLibClient.immediateOutcome(sendingState: nil, messageId: 9), .sent(messageId: 9))
        XCTAssertNil(TDLibClient.immediateOutcome(
            sendingState: .messageSendingStatePending(MessageSendingStatePending(sendingId: 0)), messageId: 9))
    }

    func testATDLibErrorKeepsItsCodeAndMessage() {
        let parts = TDLibClient.errorParts(TDLibClient.TDError.tdlibError(code: 400, message: "MEDIA_EMPTY"))
        XCTAssertEqual(parts.code, 400)
        XCTAssertEqual(parts.message, "MEDIA_EMPTY")
    }
}
