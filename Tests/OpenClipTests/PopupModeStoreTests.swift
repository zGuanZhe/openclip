import XCTest
import Core
@testable import OpenClip

@MainActor
final class PopupModeStoreTests: XCTestCase {

    func testStoreDefaults() {
        let store = PopupModeStore()
        XCTAssertEqual(store.mode, .actions)
        XCTAssertNil(store.resultCard)
    }

    func testContentModePublishesResultCard() {
        let store = PopupModeStore()
        let payload = ResultCardPayload(text: "hi", isError: false, title: "AI Tools")
        store.resultCard = payload
        store.mode = .content
        XCTAssertEqual(store.mode, PopupMode.content)
        XCTAssertEqual(store.resultCard?.text, "hi")
        XCTAssertEqual(store.resultCard?.title, "AI Tools")
    }

    func testResultCardPayloadFlagsError() {
        let payload = ResultCardPayload(text: "boom", isError: true)
        XCTAssertTrue(payload.isError)
        XCTAssertEqual(payload.title, String(localized: "AI Tools"))
    }

    func testOCRResultModePublishesRecognizedText() {
        let store = PopupModeStore()
        store.ocrResult = OCRResultPayload(text: "VLAN 是二层逻辑划分")
        store.mode = .ocrResult
        XCTAssertEqual(store.mode, PopupMode.ocrResult)
        XCTAssertEqual(store.ocrResult?.text, "VLAN 是二层逻辑划分")
    }

    func testOCRResultDefaultsToNil() {
        let store = PopupModeStore()
        XCTAssertNil(store.ocrResult)
    }

    func testOCRResultPayloadKeepsItsText() {
        let payload = OCRResultPayload(text: "VLAN 是二层逻辑划分")
        XCTAssertEqual(payload.text, "VLAN 是二层逻辑划分")
    }
}
