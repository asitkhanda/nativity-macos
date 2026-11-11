import Foundation

/// Splits the transcript into lines: one per finished segment and per sentence.
func toLines(_ text: String) -> [String] {
    text.replacingOccurrences(of: "([।.?!])[ \\t]+", with: "$1\n", options: .regularExpression)
        .split(separator: "\n", omittingEmptySubsequences: true)
        .map { $0.trimmingCharacters(in: .whitespaces) }
        .filter { !$0.isEmpty }
}
