@testable import Cilicon
import Combine
import XCTest

@MainActor
final class SSHLoggerTests: XCTestCase {
    private var sut: SSHLogger!

    override func setUp() async throws {
        sut = SSHLogger()
    }

    override func tearDown() async throws {
        sut = nil
    }

    func test_log_trimsWhitespaceAndStoresLine() {
        // When
        sut.log(string: "   hello world  \n")

        // Then
        XCTAssertEqual(sut.log.map(\.text), ["hello world"])
    }

    func test_log_ignoresEmptyOrWhitespaceOnlyInput() {
        // When
        sut.log(string: "   \n\t  ")

        // Then
        XCTAssertTrue(sut.log.isEmpty)
    }

    func test_log_splitsOnNewlines_preservingEmptyLines() {
        // When
        sut.log(string: "line1\n\nline3\n")

        // Then
        XCTAssertEqual(sut.log.map(\.text), ["line1", "", "line3"])
    }

    func test_log_respectsMaxLogChunksAndDropsOldestEntries() {
        // When Log more than the max number of chunks
        let maxLimit = SSHLogger.maxLogChunks
        let overLimit = maxLimit + 10
        for i in 0 ..< overLimit {
            sut.log(string: "line_\(i)")
        }

        // Then Oldest entries should be dropped; keep the most recent SSHLogger.maxLogChunks.
        XCTAssertEqual(sut.log.count, maxLimit)
        let firstKeptIndex = overLimit - maxLimit
        XCTAssertEqual(sut.log.first?.text, "line_\(firstKeptIndex)")
        XCTAssertEqual(sut.log.last?.text, "line_\(overLimit - 1)")
    }

    func test_log_multipleLines_attributedLogHasOneTimestampedLinePerEntry() {
        // When
        sut.log(string: "first\n\u{1B}[1;35msecond\u{1B}[0m")
        sut.flush()

        // Then
        let lines = String(sut.attributedLog.characters).split(separator: "\n", omittingEmptySubsequences: false)
        guard lines.count == 2 else { return XCTFail("expected 2 lines, got \(lines.count)") }
        XCTAssertTrue(lines[0].hasPrefix("["))
        XCTAssertTrue(lines[0].hasSuffix("] first"))
        XCTAssertTrue(lines[1].hasSuffix("] second"))
    }

    func test_log_lineWithBoldCode_attributedLogKeepsBold() throws {
        // When
        sut.log(string: "\u{1B}[1mbold")
        sut.flush()

        // Then
        let attributedLog = NSAttributedString(sut.attributedLog)
        let boldIndex = (attributedLog.string as NSString).range(of: "bold").location
        guard boldIndex != NSNotFound else { return XCTFail("\"bold\" not in \(attributedLog.string)") }
        let font = try XCTUnwrap(attributedLog.attribute(.font, at: boldIndex, effectiveRange: nil) as? NSFont)
        XCTAssertTrue(font.fontDescriptor.symbolicTraits.contains(.bold))
    }

    func test_log_plainLine_timestampHasLogFont() throws {
        // When
        sut.log(string: "plain")
        sut.flush()

        // Then
        let attributedLog = NSAttributedString(sut.attributedLog)
        let timestampFont = try XCTUnwrap(attributedLog.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)
        let textFont = try XCTUnwrap(attributedLog.attribute(.font, at: attributedLog.length - 1, effectiveRange: nil) as? NSFont)
        XCTAssertEqual(timestampFont, textFont)
    }

    func test_log_overMaxLogChunks_attributedLogDropsOldestEntries() throws {
        // When
        for i in 0 ..< SSHLogger.maxLogChunks + 1 {
            sut.log(string: "line_\(i)")
        }
        sut.flush()

        // Then
        let lines = String(sut.attributedLog.characters).split(separator: "\n")
        XCTAssertEqual(lines.count, SSHLogger.maxLogChunks)
        let firstLine = try XCTUnwrap(lines.first)
        XCTAssertTrue(firstLine.hasSuffix("] line_1"), "first line: \(firstLine)")
    }

    func test_log_beforeFlush_doesNotPublishAttributedLog() {
        // When
        sut.log(string: "line")

        // Then
        XCTAssertTrue(sut.attributedLog.characters.isEmpty)
        XCTAssertNil(sut.lastPublishedLineID)
    }

    func test_flush_afterLog_lastPublishedLineIDIsLastLoggedLine() {
        // Given
        sut.log(string: "first\nsecond")

        // When
        sut.flush()

        // Then
        XCTAssertEqual(sut.lastPublishedLineID, sut.log.last?.id)
    }

    func test_log_burstOfLines_publishesAllLinesTogetherAfterPublishInterval() async {
        // Given
        var publishedLineCounts: [Int] = []
        let published = expectation(description: "attributedLog published")
        let cancellable = sut.$attributedLog.dropFirst().sink { attributedLog in
            publishedLineCounts.append(String(attributedLog.characters).split(separator: "\n").count)
            published.fulfill()
        }
        let start = ContinuousClock.now

        // When
        sut.log(string: "first")
        sut.log(string: "second")

        // Then
        await fulfillment(of: [published], timeout: 5)
        XCTAssertGreaterThanOrEqual(ContinuousClock.now - start, SSHLogger.publishInterval)
        XCTAssertEqual(publishedLineCounts, [2])
        cancellable.cancel()
    }

    func test_log_afterScheduledPublish_publishesNextLinesAgain() async {
        // Given
        var publishedLineCounts: [Int] = []
        let firstPublish = expectation(description: "first publish")
        let secondPublish = expectation(description: "second publish")
        let cancellable = sut.$attributedLog.dropFirst().sink { attributedLog in
            publishedLineCounts.append(String(attributedLog.characters).split(separator: "\n").count)
            (publishedLineCounts.count == 1 ? firstPublish : secondPublish).fulfill()
        }
        sut.log(string: "first")
        await fulfillment(of: [firstPublish], timeout: 5)

        // When
        sut.log(string: "second")

        // Then
        await fulfillment(of: [secondPublish], timeout: 5)
        XCTAssertEqual(publishedLineCounts, [1, 2])
        cancellable.cancel()
    }

    func test_log_timestampsAreNonDecreasing() {
        // When
        sut.log(string: "first")
        sut.log(string: "second")

        // Then
        XCTAssertEqual(sut.log.count, 2)
        let firstTimestamp = sut.log[0].timestamp
        let secondTimestamp = sut.log[1].timestamp
        XCTAssertLessThanOrEqual(firstTimestamp, secondTimestamp)
    }
}
