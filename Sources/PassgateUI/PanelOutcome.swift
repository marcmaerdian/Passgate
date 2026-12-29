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
    /// Cancel, Escape, or the close button.
    case cancelled
    /// Nobody answered before the time limit.
    case timedOut
}
