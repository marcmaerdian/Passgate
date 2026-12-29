//
//  Passgate
//
//  Created by Marc Märdian on 29.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

/// A block of lines Passgate owns inside someone else's file (`~/.ssh/config`, `~/.bashrc`),
/// between two marker lines, so it can be replaced or removed again without touching the rest.
///
/// ```
/// # >>> passgate >>>
/// …
/// # <<< passgate <<<
/// ```
public enum MarkedBlock {
    public static let begin = "# >>> passgate >>>"
    public static let end = "# <<< passgate <<<"

    /// `text` with exactly one Passgate block holding `body`, at the place of the old block or
    /// appended at the end. Running it twice gives the same file.
    public static func insert(_ body: String, into text: String) -> String {
        let block = ([begin] + lines(of: body) + [end]).joined(separator: "\n")
        var fileLines = lines(of: text)
        if let range = blockRange(in: fileLines) {
            fileLines.replaceSubrange(range, with: [block])
        } else {
            // One empty line between the file's last line and the block.
            if let last = fileLines.last, !last.isEmpty { fileLines.append("") }
            fileLines.append(block)
        }
        return fileLines.joined(separator: "\n") + "\n"
    }

    /// `text` without the Passgate block (and without the empty line `insert` added before it).
    /// Unchanged if there is no complete block.
    public static func remove(from text: String) -> String {
        var fileLines = lines(of: text)
        guard let range = blockRange(in: fileLines) else { return text }
        fileLines.removeSubrange(range)
        if range.lowerBound > 0, range.lowerBound == fileLines.count, fileLines.last == "" {
            fileLines.removeLast()
        }
        return fileLines.isEmpty ? "" : fileLines.joined(separator: "\n") + "\n"
    }

    public static func contains(_ text: String) -> Bool {
        blockRange(in: lines(of: text)) != nil
    }

    /// From the begin marker to the end marker, both included. A begin without an end does not
    /// count, so a broken file is never cut short.
    static func blockRange(in lines: [String]) -> ClosedRange<Int>? {
        guard let start = lines.firstIndex(where: { trimmed($0) == begin }),
              let stop = lines[start...].firstIndex(where: { trimmed($0) == end })
        else { return nil }
        return start...stop
    }

    /// The lines between the markers, or nil without a block.
    public static func body(of text: String) -> [String]? {
        let fileLines = lines(of: text)
        guard let range = blockRange(in: fileLines) else { return nil }
        return Array(fileLines[(range.lowerBound + 1)..<range.upperBound])
    }

    /// Lines without the trailing empty piece a final line break leaves.
    public static func lines(of text: String) -> [String] {
        var result = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        if result.last == "" { result.removeLast() }
        return result
    }

    static func trimmed(_ line: String) -> String {
        String(line.drop(while: \.isWhitespace).reversed().drop(while: \.isWhitespace).reversed())
    }
}
