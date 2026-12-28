//
//  Passgate
//
//  Created by Marc Märdian on 28.12.26.
//  Copyright © 2026 Marc Märdian Software Development. All rights reserved.
//

import Darwin
import Foundation

/// Hands the password to sudo: one line on stdout.
enum PasswordOutput {
    /// - Returns: false if stdout could not be written, for example because sudo is gone.
    static func write(_ password: String) -> Bool {
        // Without this, writing to a closed pipe kills the process silently with SIGPIPE.
        // Ignored, the write fails with an error instead and the caller can report it.
        signal(SIGPIPE, SIG_IGN)

        // FileHandle writes straight to the file descriptor, there is no buffer to flush.
        // `write(contentsOf:)` throws on failure; the older `write(_:)` would crash.
        do {
            try FileHandle.standardOutput.write(contentsOf: Data((password + "\n").utf8))
            return true
        } catch {
            return false
        }
    }
}
