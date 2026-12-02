@testable import Cilicon
import XCTest

final class ANSIParserTests: XCTestCase {
    func test_parse_withoutEscapeCodes_keepsText() {
        // When
        let result = ANSIParser.parse("Waiting for VM to boot")

        // Then
        XCTAssertEqual(String(result.characters), "Waiting for VM to boot")
    }

    func test_parse_withTextBeforeFirstEscapeCode_keepsLeadingText() {
        // When
        let result = ANSIParser.parse("prefix \u{1B}[1;35mFetching Github Runner Token\u{1B}[0m")

        // Then
        XCTAssertEqual(String(result.characters), "prefix Fetching Github Runner Token")
    }

    func test_parse_withEscapeCode_stripsEscapeCharacterAndCode() {
        // When
        let result = ANSIParser.parse("\u{1B}[1;34mLiveness probe active\u{1B}[0m")

        // Then
        XCTAssertEqual(String(result.characters), "Liveness probe active")
    }

    func test_parse_withoutEscapeCharacter_stripsCode() {
        // When
        let result = ANSIParser.parse("[1;34mLiveness probe active[0m")

        // Then
        XCTAssertEqual(String(result.characters), "Liveness probe active")
    }

    func test_parse_with256ColorCodeMissingColor_doesNotCrashAndKeepsText() {
        // When
        let result = ANSIParser.parse("\u{1B}[1;38;5mtext")

        // Then
        XCTAssertEqual(String(result.characters), "text")
    }

    func test_parse_withColorCodeMissingMode_doesNotCrashAndKeepsText() {
        // When
        let result = ANSIParser.parse("\u{1B}[1;2;38mtext")

        // Then
        XCTAssertEqual(String(result.characters), "text")
    }

    func test_parse_withOverflowingColorCode_doesNotCrashAndKeepsText() {
        // When
        let result = ANSIParser.parse("\u{1B}[38;5;9223372036854775807mtext")

        // Then
        XCTAssertEqual(String(result.characters), "text")
    }

    func test_parse_with256ColorCode_appliesForegroundColor() {
        // When
        let result = ANSIParser.parse("\u{1B}[38;5;196mx")

        // Then
        XCTAssertNotNil(NSAttributedString(result).attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor)
    }

    func test_parse_withTrueColorCodeAfterOtherCode_appliesForegroundColor() throws {
        // When
        let result = ANSIParser.parse("\u{1B}[1;38;2;0;255;0mx")

        // Then
        let color = try XCTUnwrap(NSAttributedString(result).attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor)
        XCTAssertEqual(color.redComponent, 0, accuracy: 0.01)
        XCTAssertEqual(color.greenComponent, 1, accuracy: 0.01)
    }

    func test_parse_withBoldCode_appliesBoldFont() throws {
        // When
        let result = ANSIParser.parse("\u{1B}[1mbold")

        // Then
        let font = try XCTUnwrap(NSAttributedString(result).attribute(.font, at: 0, effectiveRange: nil) as? NSFont)
        XCTAssertTrue(font.fontDescriptor.symbolicTraits.contains(.bold))
    }
}
