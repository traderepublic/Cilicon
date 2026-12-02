import Foundation

@MainActor
final class SSHLogger: ObservableObject {
    static let shared = SSHLogger()

    static let maxLogChunks = 500
    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .medium
        return formatter
    }()

    init() { }

    static let publishInterval: Duration = .milliseconds(250)

    /// Not `@Published`, so logging a line doesn't redraw the view: `attributedLog` publishes the line about
    /// `publishInterval` later.
    private(set) var log: [LogChunk] = []

    /// The whole log, published at most once per `publishInterval`.
    ///
    /// The view lays out every line again on each change, on the main actor that `VMManager` also runs on.
    /// Publishing once per interval instead of once per line keeps a provisioner's burst of output from
    /// delaying the VM lifecycle.
    @Published
    private(set) var attributedLog = AttributedString()

    /// The ID of the last line in `attributedLog`. Changes only when `attributedLog` publishes, unlike `log`.
    private(set) var lastPublishedLineID: LogChunk.ID?

    private var pendingFlush: Task<Void, Never>?

    func log(string: String) {
        let trimmedString = string.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !trimmedString.isEmpty else { return }

        let timestamp = Date()
        let lines = trimmedString.split(separator: "\n", omittingEmptySubsequences: false)
        for line in lines {
            log.append(LogChunk(text: String(line), timestamp: timestamp))
        }
        if log.count > Self.maxLogChunks {
            // Drop the oldest log entries to keep only the most recent ones
            log.removeFirst(log.count - Self.maxLogChunks)
        }
        scheduleFlush()
    }

    /// Publishes the whole log to `attributedLog` now and cancels the scheduled publish.
    func flush() {
        pendingFlush?.cancel()
        pendingFlush = nil
        lastPublishedLineID = log.last?.id
        attributedLog = Self.join(log)
    }

    private func scheduleFlush() {
        guard pendingFlush == nil else { return }
        pendingFlush = Task { [weak self] in
            guard await (try? Task.sleep(for: Self.publishInterval)) != nil else { return }
            self?.flush()
        }
    }

    private static func join(_ chunks: [LogChunk]) -> AttributedString {
        var result = AttributedString()
        for (index, chunk) in chunks.enumerated() {
            if index > 0 {
                result.append(AttributedString("\n"))
            }
            result.append(chunk.attributedLine)
        }
        return result
    }

    struct LogChunk: Identifiable, Hashable {
        let id = UUID()
        let timestamp: Date
        let text: String
        /// `text` prefixed with its timestamp, with ANSI escape codes turned into attributes.
        ///
        /// Built once when the line is logged, so a publish only joins the lines instead of formatting and
        /// parsing each of them again.
        let attributedLine: AttributedString

        @MainActor
        init(text: String, timestamp: Date = Date()) {
            self.timestamp = timestamp
            self.text = text
            var line = ANSIParser.parse("[\(SSHLogger.dateFormatter.string(from: timestamp))] ")
            line.append(ANSIParser.parse(text))
            self.attributedLine = line
        }
    }
}
