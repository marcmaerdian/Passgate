//
//  Passgate
//
//  Created by Marc Märdian on 28.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

/// Terminal apps Passgate recognises in the process tree.
public enum KnownTerminal: String, CaseIterable, Sendable {
    case terminal
    case ghostty
    case iTerm

    /// Name shown in the panel.
    public var displayName: String {
        switch self {
        case .terminal: "Terminal"
        case .ghostty: "Ghostty"
        case .iTerm: "iTerm2"
        }
    }

    /// Name of the app bundle the executable lives in.
    var bundleName: String {
        switch self {
        case .terminal: "Terminal.app"
        case .ghostty: "Ghostty.app"
        case .iTerm: "iTerm.app"
        }
    }

    /// Recognises a terminal by the app bundle its executable sits in, for example
    /// `/System/Applications/Utilities/Terminal.app/Contents/MacOS/Terminal`.
    /// Only the main executable counts, helpers inside the bundle do not.
    public init?(executablePath: String) {
        let parts = executablePath.split(separator: "/")
        // Expected tail: <Name>.app / Contents / MacOS / <executable>
        guard parts.count >= 4,
              parts[parts.count - 3] == "Contents",
              parts[parts.count - 2] == "MacOS"
        else { return nil }

        let bundle = parts[parts.count - 4]
        guard let match = Self.allCases.first(where: { $0.bundleName == bundle }) else { return nil }
        self = match
    }
}
