//
//  Passgate
//
//  Created by Marc Märdian on 28.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

import Testing
@testable import PassgateCore

struct KnownTerminalTests {
    @Test(arguments: [
        ("/System/Applications/Utilities/Terminal.app/Contents/MacOS/Terminal", KnownTerminal.terminal),
        ("/Applications/Ghostty.app/Contents/MacOS/ghostty", .ghostty),
        ("/Applications/iTerm.app/Contents/MacOS/iTerm2", .iTerm),
        ("/Users/marc/Applications/Ghostty.app/Contents/MacOS/ghostty", .ghostty),
    ])
    func knownPathsAreRecognised(_ path: String, _ expected: KnownTerminal) {
        #expect(KnownTerminal(executablePath: path) == expected)
    }

    @Test(arguments: [
        "/bin/zsh",
        "/usr/bin/login",
        "/usr/bin/sudo",
        "/Applications/Xcode.app/Contents/MacOS/Xcode",
        // A helper inside the bundle is not the terminal itself.
        "/Applications/Ghostty.app/Contents/Resources/bin/helper",
        // The name must be the bundle, not just appear somewhere in the path.
        "/tmp/Terminal.app/evil",
        "",
    ])
    func otherPathsAreNotTerminals(_ path: String) {
        #expect(KnownTerminal(executablePath: path) == nil)
    }

    @Test(arguments: KnownTerminal.allCases)
    func everyTerminalHasADisplayName(_ terminal: KnownTerminal) {
        #expect(!terminal.displayName.isEmpty)
    }
}
