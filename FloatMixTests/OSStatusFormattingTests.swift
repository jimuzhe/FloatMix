import XCTest
@testable import FloatMix

final class OSStatusFormattingTests: XCTestCase {
    func testFourCCForWhat() {
        // 'what' = 0x77686174
        let status: OSStatus = 0x77686174
        XCTAssertEqual(OSStatusFormatting.fourCCString(status), "what")
        let described = OSStatusFormatting.describe(status)
        XCTAssertTrue(described.contains("what"))
        XCTAssertTrue(described.contains("OSStatus"))
    }

    func testNonPrintableHasNoFourCC() {
        let status: OSStatus = -50
        XCTAssertEqual(OSStatusFormatting.fourCCString(status), "")
        XCTAssertEqual(OSStatusFormatting.describe(status), "OSStatus(-50)")
    }

    func testNoErrDescribe() {
        let described = OSStatusFormatting.describe(noErr)
        XCTAssertTrue(described.contains("0"))
    }
}
