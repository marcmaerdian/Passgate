//
//  Passgate
//
//  Created by Marc Märdian on 29.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

#if canImport(Darwin)
import Darwin
#elseif canImport(Musl)
import Musl
#elseif canImport(Glibc)
import Glibc
#endif

/// Blocking reads and writes on a file descriptor, straight through libc.
///
/// Used for stdout (the password for sudo) and for the socket between server and Mac. No
/// Foundation and no buffering, so there is no hidden copy of a password in a buffer.
public enum FileDescriptorIO {
    /// Writes all of `bytes`, retrying after signals and short writes.
    /// - Returns: false if the other side is gone or the write failed. Ignore SIGPIPE before,
    ///   otherwise a closed pipe ends the process instead.
    public static func writeAll(_ bytes: [UInt8], to descriptor: Int32) -> Bool {
        bytes.withUnsafeBytes { buffer in
            var offset = 0
            while offset < buffer.count {
                let written = write(descriptor, buffer.baseAddress! + offset, buffer.count - offset)
                if written < 0 {
                    if errno == EINTR { continue }
                    return false
                }
                offset += written
            }
            return true
        }
    }

    /// Reads exactly `count` bytes.
    /// - Returns: `nil` on end of file, error, or a timeout set with `SO_RCVTIMEO`.
    public static func readExactly(_ count: Int, from descriptor: Int32) -> [UInt8]? {
        var bytes = [UInt8](repeating: 0, count: count)
        let complete = bytes.withUnsafeMutableBytes { buffer -> Bool in
            var offset = 0
            while offset < count {
                let received = read(descriptor, buffer.baseAddress! + offset, count - offset)
                if received < 0 && errno == EINTR { continue }
                guard received > 0 else { return false }
                offset += received
            }
            return true
        }
        return complete ? bytes : nil
    }

    /// Reads one frame: header, size check, then exactly the announced payload.
    /// The size is checked before the payload buffer is allocated.
    public static func readFrame(from descriptor: Int32) throws(WireError) -> [UInt8] {
        guard let header = readExactly(WireFormat.headerSize, from: descriptor) else { throw .truncated }
        let length = try WireFormat.payloadLength(header: header)
        guard let payload = readExactly(length, from: descriptor) else { throw .truncated }
        return header + payload
    }

    /// Stops core dumps for this process, so a crash cannot write a password to disk.
    public static func disableCoreDumps() {
        var limit = rlimit(rlim_cur: 0, rlim_max: 0)
        #if canImport(Glibc) && !canImport(Musl)
        _ = setrlimit(__rlimit_resource_t(RLIMIT_CORE.rawValue), &limit)
        #else
        _ = setrlimit(RLIMIT_CORE, &limit)
        #endif
    }
}
