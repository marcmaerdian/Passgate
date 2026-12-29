//
//  Passgate
//
//  Created by Marc Märdian on 28.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

/// Cleans the prompt text before it is shown anywhere.
///
/// The prompt comes from outside: anyone can set it with `sudo -p`. It must not be able to
/// distort the panel, so everything that could change the layout or hide text is removed.
public enum PromptSanitizer {
    /// Longest prompt that is shown, counted in visible characters.
    public static let maxLength = 120

    /// Format characters that are needed for correct text and cannot reorder it:
    /// U+200D (zero width joiner) glues emoji like 👨‍👩‍👧 together, U+200C (zero width
    /// non-joiner) is needed by scripts such as Persian.
    static let keptFormatCharacters: Set<Unicode.Scalar> = ["\u{200C}", "\u{200D}"]

    /// Returns the cleaned text, or `nil` if nothing readable is left.
    public static func sanitize(_ text: String) -> String? {
        // Control characters (Cc) become spaces, so "a\nb" stays two words.
        // Format characters (Cf) are dropped: bidi overrides like U+202E can reverse text,
        // zero-width spaces can hide it. Only the joiners stay, see `keptFormatCharacters`.
        var scalars = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            switch scalar.properties.generalCategory {
            case .control, .lineSeparator, .paragraphSeparator:
                scalars.append(" ")
            case .format where !keptFormatCharacters.contains(scalar):
                continue
            default:
                scalars.append(scalar)
            }
        }

        // Collapse every run of whitespace into one space and trim both ends.
        let words = String(scalars).split(whereSeparator: \.isWhitespace)
        let cleaned = words.joined(separator: " ")
        guard !cleaned.isEmpty else { return nil }

        // Count Characters, not bytes, so an emoji or umlaut is never cut in half.
        guard cleaned.count > maxLength else { return cleaned }
        return String(cleaned.prefix(maxLength - 1)) + "…"
    }
}
