//
//  Passgate
//
//  Created by Marc Märdian on 28.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

import Testing
@testable import PassgateCore

struct PromptSanitizerTests {
    @Test
    func standardPromptStaysAsIs() {
        #expect(PromptSanitizer.sanitize("Password:") == "Password:")
    }

    @Test(arguments: ["", "   ", "\n\t", "\u{202E}\u{200B}"])
    func emptyOrInvisibleBecomesNil(_ text: String) {
        #expect(PromptSanitizer.sanitize(text) == nil)
    }

    @Test
    func controlCharactersBecomeSpaces() {
        #expect(PromptSanitizer.sanitize("line one\nline two\r\n\tend") == "line one line two end")
    }

    @Test
    func escapeSequencesLoseTheirEscape() {
        // ESC is a control character; the harmless rest stays visible as plain text.
        #expect(PromptSanitizer.sanitize("\u{1B}[31mred") == "[31mred")
    }

    @Test
    func bidiOverrideAndZeroWidthAreRemoved() {
        #expect(PromptSanitizer.sanitize("pass\u{202E}word\u{200B}:") == "password:")
    }

    @Test
    func whitespaceIsCollapsedAndTrimmed() {
        #expect(PromptSanitizer.sanitize("  a    b  ") == "a b")
    }

    @Test
    func longTextIsCutWithEllipsis() throws {
        let result = try #require(PromptSanitizer.sanitize(String(repeating: "x", count: 500)))
        #expect(result.count == PromptSanitizer.maxLength)
        #expect(result.hasSuffix("…"))
    }

    @Test
    func textAtTheLimitIsNotCut() {
        let text = String(repeating: "x", count: PromptSanitizer.maxLength)
        #expect(PromptSanitizer.sanitize(text) == text)
    }

    @Test
    func joinedEmojiStaysWhole() {
        #expect(PromptSanitizer.sanitize("Family 👨‍👩‍👧") == "Family 👨‍👩‍👧")
    }

    @Test
    func emojiIsNeverCutInHalf() throws {
        let result = try #require(PromptSanitizer.sanitize(String(repeating: "👨‍👩‍👧", count: 200)))
        #expect(result.count == PromptSanitizer.maxLength)
        #expect(result.dropLast().allSatisfy { $0 == "👨‍👩‍👧" })
    }
}
