import Foundation

/// Which lines of a finding's code a preview shows when the finding spans several lines, such as a function
/// that's too long: all of a short span, or a long one's start and its last few lines, so the preview shows where
/// the code begins and ends without embedding all of it.
enum SpanPreview {
    /// How many of a long span's last lines a preview keeps.
    static let tailLines = 3

    /// The parts of a span to show.
    ///
    /// - Parameters:
    ///   - line: The span's first line.
    ///   - end: Its last line, after `line`.
    ///   - limit: The most lines to show, more than `tailLines`.
    /// - Returns: The whole span, or its first `limit - tailLines` lines and its last `tailLines`, in line order.
    static func ranges(from line: Int, to end: Int, limit: Int) -> [ClosedRange<Int>] {
        guard end - line + 1 > limit else { return [line...end] }
        return [line...(line + limit - tailLines - 1), (end - tailLines + 1)...end]
    }
}
