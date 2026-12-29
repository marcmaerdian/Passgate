//
//  Passgate
//
//  Created by Marc Märdian on 28.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

import Darwin
import PassgateCore

/// Hands the password to sudo: one line on stdout.
enum PasswordOutput {
    /// - Returns: false if stdout could not be written, for example because sudo is gone.
    static func write(_ password: String) -> Bool {
        // Without this, writing to a closed pipe kills the process silently with SIGPIPE.
        // Ignored, the write fails with an error instead and the caller can report it.
        signal(SIGPIPE, SIG_IGN)

        // Straight to the file descriptor, no buffer that could keep a copy. The byte copy
        // made here is wiped right after; the String itself cannot be wiped (see AskpassFlow).
        var line = Array(password.utf8)
        line.append(0x0A)
        defer { WireFormat.wipe(&line) }
        return FileDescriptorIO.writeAll(line, to: STDOUT_FILENO)
    }
}
