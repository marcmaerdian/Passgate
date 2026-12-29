//
//  Passgate
//
//  Created by Marc Märdian on 28.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

/// How the panel was closed.
public enum PanelOutcome: Equatable, Sendable {
    /// OK or Enter with a non-empty field.
    case password(String)
    /// Touch ID approved sending the saved password.
    case savedPasswordApproved
    /// Cancel, Escape, or the close button.
    case cancelled
    /// Nobody answered before the time limit.
    case timedOut
}

/// The red line in the status row.
public enum PanelNotice: Equatable, Sendable {
    case wrongPassword
    case savedRejected
    case savedUnusable
    case touchIDFailed

    var text: String {
        switch self {
        case .wrongPassword: "Wrong password, try again"
        case .savedRejected: "Saved password was rejected and has been removed"
        case .savedUnusable: "Saved password can no longer be opened and has been removed"
        case .touchIDFailed: "Touch ID did not go through, type the password"
        }
    }
}

/// The "remember" checkbox.
public struct RememberChoice: Equatable, Sendable {
    public let label: String
    public let startsChecked: Bool

    public init(label: String, startsChecked: Bool) {
        self.label = label
        self.startsChecked = startsChecked
    }
}

/// A saved password is waiting behind Touch ID.
@MainActor
public struct SavedPasswordAsk {
    public enum Answer: Sendable {
        case approved
        /// The system dialog was cancelled, or Touch ID failed.
        case notApproved
    }

    /// Asks the system for Touch ID; the text completes "Passgate is trying to …".
    public let reason: String
    /// What happens once the panel shows: the system Touch ID dialog. The reply may come on
    /// any thread.
    public let unlock: @MainActor (String, @escaping @Sendable (Answer) -> Void) -> Void
    /// Closes the system dialog again.
    public let cancel: @MainActor () -> Void
    /// What the box offers when the user prefers to type: the checkbox below the field then.
    public let rememberInstead: RememberChoice?

    public init(
        reason: String,
        unlock: @escaping @MainActor (String, @escaping @Sendable (Answer) -> Void) -> Void,
        cancel: @escaping @MainActor () -> Void,
        rememberInstead: RememberChoice?
    ) {
        self.reason = reason
        self.unlock = unlock
        self.cancel = cancel
        self.rememberInstead = rememberInstead
    }
}
