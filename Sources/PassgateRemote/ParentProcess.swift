//
//  Passgate
//
//  Created by Marc Märdian on 29.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

/// The process that started the helper, which is sudo when it runs as SUDO_ASKPASS.
///
/// Used for two things: telling repeated calls of the same sudo apart (attempt count), and
/// showing sudo's command line on the Mac. Both only for display.
public struct ParentProcess: Equatable, Sendable {
    public let pid: Int32
    /// Start time in the kernel's own unit (clock ticks since boot on Linux). Only compared,
    /// never converted: together with the pid it identifies one process.
    public let startTime: UInt64

    public init(pid: Int32, startTime: UInt64) {
        self.pid = pid
        self.startTime = startTime
    }

    /// The parent of this process, `nil` if its start time cannot be read.
    public static func current() -> ParentProcess? {
        let pid = getppid()
        #if os(Linux)
        guard let stat = LibC.readFile("/proc/\(pid)/stat"),
              let start = startTime(fromStat: String(decoding: stat, as: UTF8.self))
        else { return nil }
        return ParentProcess(pid: pid, startTime: start)
        #else
        // macOS builds of the helper are for tests only; there the pid alone is enough.
        return ParentProcess(pid: pid, startTime: 0)
        #endif
    }

    /// sudo's command line from `/proc/<pid>/cmdline`, arguments joined by spaces.
    /// `nil` where /proc hides it (mount option `hidepid`) or on macOS.
    public static func commandLine(of pid: Int32) -> String? {
        #if os(Linux)
        return LibC.readFile("/proc/\(pid)/cmdline").flatMap(parseCommandLine)
        #else
        return nil
        #endif
    }

    /// Field 22 (`starttime`) of a `/proc/<pid>/stat` line.
    ///
    /// Field 2 is the program name in parentheses and may itself contain spaces and `)`, so
    /// counting starts after the *last* `)`: what follows is field 3 onwards.
    static func startTime(fromStat line: String) -> UInt64? {
        guard let close = line.lastIndex(of: ")") else { return nil }
        let fields = line[line.index(after: close)...].split(separator: " ")
        // fields[0] is field 3 (state), so field 22 is fields[19].
        guard fields.count > 19 else { return nil }
        return UInt64(fields[19])
    }

    /// `/proc/<pid>/cmdline` is the arguments, each ending in a NUL byte.
    static func parseCommandLine(_ bytes: [UInt8]) -> String? {
        let arguments = bytes.split(separator: 0, omittingEmptySubsequences: false)
            .map { String(decoding: $0, as: UTF8.self) }
        // The trailing NUL leaves one empty piece at the end.
        let trimmed = arguments.last == "" ? Array(arguments.dropLast()) : arguments
        guard !trimmed.isEmpty else { return nil }
        return trimmed.joined(separator: " ")
    }
}
