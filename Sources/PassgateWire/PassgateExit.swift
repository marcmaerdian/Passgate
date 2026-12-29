//
//  Passgate
//
//  Created by Marc Märdian on 28.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

/// Every way `passgate`, `passgate-askpass` and `passgate-remote` can exit, defined in exactly
/// this one place.
///
/// sudo only distinguishes 0 from everything else: on 0 it reads the password from stdout,
/// otherwise it gives up. The finer codes are meant for scripts and for debugging.
///
/// Lives in the platform neutral `PassgateWire` module, because the agent on the Mac sends these
/// codes to `passgate-remote` on a server, which exits with them.
///
/// Code 64 is missing on purpose: Swift Argument Parser returns it on its own for usage
/// errors, such as an unknown subcommand.
public enum PassgateExit: Int32, CaseIterable, Sendable {
    /// The password was handed over.
    case success = 0
    /// Escape, the cancel button, or the window was closed.
    case cancelled = 1
    /// Nobody answered in time.
    case timedOut = 2
    /// Neither a graphical session nor a terminal, so there is nobody to ask.
    case noSession = 3
    /// Something unexpected went wrong inside the program.
    case internalError = 4
    /// `passgate-remote` and `passgate agent` speak different protocol versions.
    case protocolMismatch = 5

    /// Short message for stderr. Never contains the password or anything about it.
    public var message: String {
        switch self {
        case .success: "Password handed over"
        case .cancelled: "Cancelled"
        case .timedOut: "Timed out"
        case .noSession: "No graphical session and no terminal to ask for the password"
        case .internalError: "Internal error"
        case .protocolMismatch: "Passgate on the Mac and on the server speak different protocol versions, update both"
        }
    }
}
