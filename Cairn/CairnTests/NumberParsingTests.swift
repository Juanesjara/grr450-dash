import XCTest
@testable import Cairn

final class NumberParsingTests: XCTestCase {
    private func assertParsed(_ value: Double?, _ expected: Double,
                              file: StaticString = #filePath, line: UInt = #line) {
        guard let value else {
            return XCTFail("expected \(expected), got nil", file: file, line: line)
        }
        XCTAssertEqual(value, expected, accuracy: 0.001, file: file, line: line)
    }

    func testPositiveAcceptsPlainAndCommaDecimals() {
        assertParsed(NumberParsing.positiveDouble("12.5"), 12.5)
        assertParsed(NumberParsing.positiveDouble("12,5"), 12.5)
        assertParsed(NumberParsing.positiveDouble(" 450 "), 450)
        assertParsed(NumberParsing.positiveDouble("₹450"), 450)
    }

    func testPositiveRejectsZeroNegativeAndGarbage() {
        XCTAssertNil(NumberParsing.positiveDouble(""))
        XCTAssertNil(NumberParsing.positiveDouble("0"))
        XCTAssertNil(NumberParsing.positiveDouble("-5"))
        XCTAssertNil(NumberParsing.positiveDouble("abc"))
        XCTAssertNil(NumberParsing.positiveDouble("12a"))
    }

    func testNonNegativeAllowsZeroButNotGarbage() {
        assertParsed(NumberParsing.nonNegativeDouble("0"), 0)
        assertParsed(NumberParsing.nonNegativeDouble("1831"), 1831)
        XCTAssertNil(NumberParsing.nonNegativeDouble("-1"))
        XCTAssertNil(NumberParsing.nonNegativeDouble(""))
        XCTAssertNil(NumberParsing.nonNegativeDouble("abc"))
    }
}
