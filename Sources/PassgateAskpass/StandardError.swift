//
//  Passgate
//
//  Created by Marc Märdian on 28.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

import Foundation

/// Messages for the user. They go to stderr, because sudo reads stdout as the password.
public enum StandardError {
    /// Writes one line, prefixed with `passgate:`. Never pass the password or anything about it.
    public static func write(_ message: String) {
        // `write(contentsOf:)` throws instead of crashing when the other side is gone.
        try? FileHandle.standardError.write(contentsOf: Data("passgate: \(message)\n".utf8))
    }
}
