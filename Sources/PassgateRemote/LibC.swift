//
//  Passgate
//
//  Created by Marc Märdian on 29.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

// The C library of the platform: Musl in the static Linux build, Glibc in a normal Linux build,
// Darwin on the Mac (where the helper is built for the tests). Re-exported for this module.
#if canImport(Darwin)
@_exported import Darwin
#elseif canImport(Musl)
@_exported import Musl
#elseif canImport(Glibc)
@_exported import Glibc
#endif

/// Small libc helpers shared by the helper's files.
enum LibC {
    /// The value of an environment variable, `nil` if unset or empty.
    static func environment(_ name: String) -> String? {
        guard let value = getenv(name) else { return nil }
        let text = String(cString: value)
        return text.isEmpty ? nil : text
    }

    /// Reads a whole small file (for example under /proc). `nil` if it cannot be opened.
    static func readFile(_ path: String, limit: Int = 64 * 1024) -> [UInt8]? {
        let descriptor = open(path, O_RDONLY | O_CLOEXEC)
        guard descriptor >= 0 else { return nil }
        defer { close(descriptor) }

        var result: [UInt8] = []
        var chunk = [UInt8](repeating: 0, count: 4096)
        while result.count < limit {
            let count = chunk.withUnsafeMutableBytes { read(descriptor, $0.baseAddress, $0.count) }
            if count < 0 && errno == EINTR { continue }
            guard count > 0 else { break }
            result.append(contentsOf: chunk[0..<count])
        }
        return Array(result.prefix(limit))
    }

    /// The login name of the current user, from the password database, then `$USER`.
    static func userName() -> String? {
        if let entry = getpwuid(getuid()), let name = entry.pointee.pw_name {
            return String(cString: name)
        }
        return environment("USER")
    }

    /// The machine's own name (`uname -n`).
    static func nodeName() -> String? {
        var info = utsname()
        guard uname(&info) == 0 else { return nil }
        return withUnsafeBytes(of: &info.nodename) { buffer in
            let bytes = buffer.prefix { $0 != 0 }
            return bytes.isEmpty ? nil : String(decoding: bytes, as: UTF8.self)
        }
    }

    /// Seconds since 1970.
    static func now() -> Int {
        Int(time(nil))
    }
}
