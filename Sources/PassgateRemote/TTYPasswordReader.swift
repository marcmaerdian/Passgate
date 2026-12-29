//
//  Passgate
//
//  Created by Marc Märdian on 29.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

import PassgateWire

/// The terminal state to put back if a signal arrives while echo is off. Only touched from the
/// main thread and from the signal handler, which reads it once and exits.
nonisolated(unsafe) private var savedTerminal: (descriptor: Int32, state: termios)?

/// Asks for the password on the server's own terminal, without echo.
///
/// The fallback when no Mac answers: ssh without the forward, the console, a dead socket. Works
/// like `readpassphrase` (which Musl lacks): `/dev/tty` instead of stdin and stdout, because
/// stdout is the pipe sudo reads the password from.
public enum TTYPasswordReader {
    /// Longest password read; the rest of a longer line is dropped.
    static let maxLength = 1024

    /// - Returns: The typed bytes without the line break, or `nil` without a terminal.
    public static func read(prompt: String) -> [UInt8]? {
        let tty = open("/dev/tty", O_RDWR | O_NOCTTY | O_CLOEXEC)
        guard tty >= 0 else { return nil }
        defer { close(tty) }

        var original = termios()
        guard tcgetattr(tty, &original) == 0 else { return nil }

        _ = FileDescriptorIO.writeAll(Array(prompt.utf8), to: tty)

        var silent = original
        silent.c_lflag &= ~tcflag_t(ECHO | ECHONL)
        savedTerminal = (tty, original)
        installSignalHandlers()
        defer {
            _ = tcsetattr(tty, TCSAFLUSH, &original)
            savedTerminal = nil
            // The user's Enter was not echoed; end the prompt line ourselves.
            _ = FileDescriptorIO.writeAll([0x0A], to: tty)
        }
        guard tcsetattr(tty, TCSAFLUSH, &silent) == 0 else { return nil }

        var password: [UInt8] = []
        var byte: UInt8 = 0
        while true {
            let count = Glue.read(tty, &byte)
            if count < 0 && errno == EINTR { continue }
            guard count == 1, byte != 0x0A, byte != 0x0D else { break }
            if password.count < maxLength { password.append(byte) }
        }
        byte = 0
        return password
    }

    /// SIGINT, SIGTERM, SIGHUP, SIGQUIT: put the terminal back, then die of the signal as usual,
    /// so Ctrl-C does not leave a terminal without echo behind.
    private static func installSignalHandlers() {
        for signalNumber in [SIGINT, SIGTERM, SIGHUP, SIGQUIT] {
            signal(signalNumber) { received in
                if var saved = savedTerminal {
                    _ = tcsetattr(saved.descriptor, TCSAFLUSH, &saved.state)
                }
                signal(received, SIG_DFL)
                raise(received)
            }
        }
    }
}

/// One-byte read, named so it does not clash with `TTYPasswordReader.read`.
private enum Glue {
    static func read(_ descriptor: Int32, _ byte: inout UInt8) -> Int {
        withUnsafeMutableBytes(of: &byte) { buffer in
            #if canImport(Darwin)
            Darwin.read(descriptor, buffer.baseAddress, 1)
            #elseif canImport(Musl)
            Musl.read(descriptor, buffer.baseAddress, 1)
            #else
            Glibc.read(descriptor, buffer.baseAddress, 1)
            #endif
        }
    }
}
