import XCTest
@testable import Cairn

final class AppAppearanceTests: XCTestCase {
    func testColorSchemeMapping() {
        XCTAssertNil(AppAppearance.system.colorScheme)
        XCTAssertEqual(AppAppearance.light.colorScheme, .light)
        XCTAssertEqual(AppAppearance.dark.colorScheme, .dark)
    }

    func testPersistedRawValuesRoundTrip() {
        for appearance in AppAppearance.allCases {
            XCTAssertEqual(AppAppearance(rawValue: appearance.rawValue), appearance)
        }
        XCTAssertNil(AppAppearance(rawValue: "bogus"))
    }
}
