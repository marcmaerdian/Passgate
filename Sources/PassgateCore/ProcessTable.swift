//
//  Passgate
//
//  Created by Marc Märdian on 28.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

import Darwin
import Foundation

/// Thin wrappers around the Darwin calls that read the process table.
///
/// Every function returns `nil` instead of failing: the information is only used for
/// display, and some of it is not available across users (sudo runs as root).
enum ProcessTable {
    /// The command line of `pid` as `/bin/ps` shows it, arguments joined by spaces.
    ///
    /// `/bin/ps` is setuid root, so it can read what `arguments(of:)` cannot: the arguments of
    /// root and setuid processes such as sudo. Absolute path, so no `ps` from `PATH` is used.
    static func commandLineViaPS(of pid: pid_t) -> String? {
        let process = Process()
        process.executableURL = URL(filePath: "/bin/ps")
        // -ww: no width limit. args=: only the command line, without a header.
        process.arguments = ["-ww", "-o", "args=", "-p", String(pid)]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            return nil
        }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }

        let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    /// Kernel info for one process (`sysctl` with `KERN_PROC_PID`), `nil` if there is none.
    static func info(of pid: pid_t) -> kinfo_proc? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]

        guard sysctl(&mib, u_int(mib.count), &info, &size, nil, 0) == 0 else { return nil }
        // For an unknown PID sysctl still succeeds, but returns no data.
        guard size > 0, info.kp_proc.p_pid == pid else { return nil }
        return info
    }

    /// The parent of `pid`, `nil` if `pid` does not exist.
    static func parentPID(of pid: pid_t) -> pid_t? {
        info(of: pid).map { $0.kp_eproc.e_ppid }
    }

    /// Full path of the executable, for example
    /// `/System/Applications/Utilities/Terminal.app/Contents/MacOS/Terminal`.
    static func executablePath(of pid: pid_t) -> String? {
        // PROC_PIDPATHINFO_MAXSIZE is a C macro Swift cannot import, this is its value.
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard length > 0 else { return nil }
        return String(decoding: buffer.prefix(Int(length)).map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    /// The command line of `pid` (`KERN_PROCARGS2`), `argv[0]` first.
    /// Usually `nil` for processes of other users, root processes included.
    static func arguments(of pid: pid_t) -> [String]? {
        var maxSize: Int32 = 0
        var maxSizeLength = MemoryLayout<Int32>.size
        var argMaxMib: [Int32] = [CTL_KERN, KERN_ARGMAX]
        guard sysctl(&argMaxMib, 2, &maxSize, &maxSizeLength, nil, 0) == 0, maxSize > 0 else {
            return nil
        }

        var buffer = [UInt8](repeating: 0, count: Int(maxSize))
        var size = buffer.count
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        guard sysctl(&mib, u_int(mib.count), &buffer, &size, nil, 0) == 0 else { return nil }
        return parseArguments(Array(buffer.prefix(size)))
    }

    /// Reads the `KERN_PROCARGS2` layout:
    /// `argc` (Int32) · executable path · NUL padding · `argc` NUL-terminated strings · environment.
    /// Separate from the call so it can be tested with hand-made bytes.
    static func parseArguments(_ bytes: [UInt8]) -> [String]? {
        let countSize = MemoryLayout<Int32>.size
        guard bytes.count > countSize else { return nil }
        let argc = bytes.prefix(countSize).withUnsafeBytes { $0.loadUnaligned(as: Int32.self) }
        guard argc > 0 else { return nil }

        var index = countSize
        // Skip the executable path, then the padding after it.
        while index < bytes.count, bytes[index] != 0 { index += 1 }
        while index < bytes.count, bytes[index] == 0 { index += 1 }

        var arguments: [String] = []
        while arguments.count < Int(argc), index < bytes.count {
            let start = index
            while index < bytes.count, bytes[index] != 0 { index += 1 }
            arguments.append(String(decoding: bytes[start..<index], as: UTF8.self))
            index += 1
        }
        return arguments.count == Int(argc) ? arguments : nil
    }
}
