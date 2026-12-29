//
//  Passgate
//
//  Created by Marc Märdian on 29.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

import Foundation

/// Runs external programs (ssh, scp) for `setup` and `remote`, or only prints them in a dry run.
struct CommandRunner {
    let dryRun: Bool

    /// ssh and scp; `$PASSGATE_SSH` / `$PASSGATE_SCP` replace them in tests, with stand-ins
    /// that act on a local folder instead of a server.
    static var ssh: String { ProcessInfo.processInfo.environment["PASSGATE_SSH"] ?? "/usr/bin/ssh" }
    static var scp: String { ProcessInfo.processInfo.environment["PASSGATE_SCP"] ?? "/usr/bin/scp" }

    struct Failure: Error, CustomStringConvertible {
        let description: String
        var exitCode: Int32? = nil
    }

    /// Runs `executable` with `arguments`, `input` on stdin, and returns stdout.
    /// In a dry run it prints the command and returns `dryRunOutput`.
    @discardableResult
    func run(_ executable: String, _ arguments: [String], input: Data? = nil, dryRunOutput: String = "") throws -> String {
        let line = ([executable] + arguments).map(Self.shellQuoted).joined(separator: " ")
        if dryRun {
            print("  $ \(line)" + (input == nil ? "" : "   (with \(input!.count) bytes on stdin)"))
            return dryRunOutput
        }

        let process = Process()
        process.executableURL = URL(filePath: executable)
        process.arguments = arguments
        let output = Pipe()
        process.standardOutput = output
        let inputPipe = Pipe()
        process.standardInput = input == nil ? FileHandle.nullDevice : inputPipe

        try process.run()
        if let input {
            try inputPipe.fileHandleForWriting.write(contentsOf: input)
            try inputPipe.fileHandleForWriting.close()
        }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw Failure(description: "\(line) failed with exit code \(process.terminationStatus)", exitCode: process.terminationStatus)
        }
        return String(decoding: data, as: UTF8.self)
    }

    /// Writes `text` to `url`, or prints it in a dry run.
    /// - Parameter preview: What a dry run shows instead of the whole file, for example only
    ///   the block that changes in a file of the user's.
    func write(_ text: String, to url: URL, mode: Int = 0o644, preview: String? = nil) throws {
        if dryRun {
            print("  would write \(url.path(percentEncoded: false))\(preview == nil ? "" : ", containing"):")
            print((preview ?? text).split(separator: "\n", omittingEmptySubsequences: false).map { "    | \($0)" }.joined(separator: "\n"))
            return
        }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: url.path(percentEncoded: false))
    }

    /// Single quotes for display, so a printed command can be copied into a shell.
    static func shellQuoted(_ word: String) -> String {
        let safe = word.allSatisfy { $0.isLetter || $0.isNumber || "-_./:@=%+,".contains($0) }
        return safe && !word.isEmpty ? word : "'" + word.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
