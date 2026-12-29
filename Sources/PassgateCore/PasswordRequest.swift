//
//  Passgate
//
//  Created by Marc Märdian on 28.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

/// One request for a password: what to show, for whom, and which attempt this is.
///
/// Built from the prompt sudo passes as the first argument. On macOS that is usually just
/// "Password:", so the user name normally comes from the current user. With a custom prompt
/// such as `sudo -p "[sudo] password for %p: "` it is read from the text.
public struct PasswordRequest: Equatable, Sendable {
    /// Cleaned prompt text, `nil` if there was none or nothing readable was left.
    public let promptText: String?
    /// The account whose password is asked for.
    public let user: String
    /// 1 for the first try, 2 and up after a wrong password.
    public let attempt: Int

    /// - Parameters:
    ///   - prompt: Raw prompt text as passed by sudo, untrusted.
    ///   - currentUser: Fallback if the prompt names no valid user.
    ///   - attempt: Attempt number, values below 1 count as 1.
    public init(prompt: String?, currentUser: String, attempt: Int = 1) {
        let cleaned = prompt.flatMap(PromptSanitizer.sanitize)
        self.promptText = cleaned
        self.user = cleaned.flatMap(Self.userName(in:)) ?? currentUser
        self.attempt = max(1, attempt)
    }

    /// Reads the user from "… password for <name>:". Only plain account names are accepted,
    /// anything else falls back to the current user instead of showing odd text as a name.
    static func userName(in prompt: String) -> String? {
        let pattern = /password for ([A-Za-z0-9._-]{1,32}):/.ignoresCase()
        return prompt.firstMatch(of: pattern).map { String($0.1) }
    }
}
