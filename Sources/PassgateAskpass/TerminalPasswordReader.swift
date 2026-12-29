//
//  Passgate
//
//  Created by Marc Märdian on 28.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

import Darwin
import PassgateCore

/// Asks for the password in the terminal, without echo.
///
/// Uses `readpassphrase` from libc: it talks to `/dev/tty` directly, not to stdin and stdout.
/// That matters here, because stdout is the pipe sudo reads the password from.
enum TerminalPasswordReader {
    /// Longest password read. Longer input is cut off by `readpassphrase`.
    static let bufferSize = 1024

    /// - Returns: The typed password, possibly empty, or `nil` if the terminal could not be used.
    ///   Ctrl-C ends the process (readpassphrase restores the terminal and re-raises the signal).
    static func read(for request: PasswordRequest) -> String? {
        // sudo prints "Sorry, try again." itself after a wrong password, so no extra hint here.
        let prompt = (request.promptText ?? "Password:") + " "

        var buffer = [CChar](repeating: 0, count: bufferSize)
        defer {
            // Wipe the copy in this buffer. memset_s cannot be optimised away like memset.
            _ = buffer.withUnsafeMutableBytes { memset_s($0.baseAddress, $0.count, 0, $0.count) }
        }

        let result = buffer.withUnsafeMutableBufferPointer { pointer in
            readpassphrase(prompt, pointer.baseAddress, pointer.count, RPP_REQUIRE_TTY)
        }
        guard result != nil else { return nil }

        // Decoded straight from the buffer, without an intermediate array that would stay unwiped.
        let length = buffer.firstIndex(of: 0) ?? buffer.count
        return buffer.withUnsafeBytes { bytes in
            String(decoding: UnsafeRawBufferPointer(rebasing: bytes[..<length]), as: UTF8.self)
        }
    }
}
