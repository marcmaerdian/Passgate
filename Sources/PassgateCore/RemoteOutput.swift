//
//  Passgate
//
//  Created by Marc Märdian on 29.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

/// Reads what `passgate remote` gets back from commands on a server.
///
/// bash runs `~/.bashrc` even for `ssh host command`, so the output may start with whatever
/// that prints. Everything Passgate needs is therefore fenced with marker lines or matched by
/// its own shape, never taken as the whole output.
public enum RemoteOutput {
    public static let fileBegin = "PASSGATE_FILE_BEGIN"
    public static let fileEnd = "PASSGATE_FILE_END"
    public static let fileExists = "PASSGATE_FILE_EXISTS"

    /// Shell command that prints `file` between the markers. The extra `echo` makes sure the
    /// end marker is on its own line even if the file lacks a final line break.
    public static func catCommand(_ file: String) -> String {
        "echo \(fileBegin); cat \(file); echo; echo \(fileEnd)"
    }

    /// Shell command that prints the exists marker if `file` is a regular file.
    public static func existsCommand(_ file: String) -> String {
        "test -f \(file) && echo \(fileExists) || true"
    }

    /// The file content from the output of `catCommand`, `nil` without both markers.
    public static func fileContent(_ output: String) -> String? {
        let lines = MarkedBlock.lines(of: output)
        guard let start = lines.firstIndex(of: fileBegin),
              let stop = lines.lastIndex(of: fileEnd), start < stop
        else { return nil }
        var content = Array(lines[(start + 1)..<stop])
        // Drop the line the extra `echo` added.
        if content.last == "" { content.removeLast() }
        return content.isEmpty ? "" : content.joined(separator: "\n") + "\n"
    }

    public static func exists(_ output: String) -> Bool {
        MarkedBlock.lines(of: output).contains(fileExists)
    }

    /// The hash from `sha256sum <path>` output: the line for `path`, `nil` if there is none.
    public static func sha256(_ output: String, path: String) -> String? {
        MarkedBlock.lines(of: output).last { $0.hasSuffix(path) }.flatMap(ChecksumLine.sha256)
    }
}
