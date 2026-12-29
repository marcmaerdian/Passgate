//
//  Passgate
//
//  Created by Marc Märdian on 28.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

import Testing
@testable import PassgateCore

/// The full table: 4 yes/no inputs, 16 situations, each with the expected channel.
struct PromptChannelTests {
    private func choose(gui: Bool, ssh: Bool, prefersTerminal: Bool, tty: Bool) -> PromptChannel {
        PromptChannel.choose(for: .init(
            hasGraphicalSession: gui,
            isRemote: ssh,
            prefersTerminal: prefersTerminal,
            hasTerminal: tty
        ))
    }

    @Test
    func atTheMacWithTerminalShowsPanel() {
        #expect(choose(gui: true, ssh: false, prefersTerminal: false, tty: true) == .panel)
    }

    @Test
    func atTheMacWithoutTerminalShowsPanel() {
        // For example a GUI app that calls sudo -A: no terminal, but someone at the screen.
        #expect(choose(gui: true, ssh: false, prefersTerminal: false, tty: false) == .panel)
    }

    @Test
    func overSshAsksInTerminal() {
        #expect(choose(gui: false, ssh: true, prefersTerminal: false, tty: true) == .terminal)
    }

    @Test
    func overSshWhileGuiSessionIsOpenStillAsksInTerminal() {
        // The panel would appear on a screen nobody is looking at, and sudo would hang.
        #expect(choose(gui: true, ssh: true, prefersTerminal: false, tty: true) == .terminal)
    }

    @Test
    func preferenceForcesTerminal() {
        #expect(choose(gui: true, ssh: false, prefersTerminal: true, tty: true) == .terminal)
    }

    @Test
    func preferenceWithoutTerminalIsUnavailable() {
        #expect(choose(gui: true, ssh: false, prefersTerminal: true, tty: false) == .unavailable)
    }

    @Test(arguments: [
        (false, false), (false, true),
    ])
    func noScreenAndNoTerminalIsUnavailable(_ ssh: Bool, _ prefersTerminal: Bool) {
        #expect(choose(gui: false, ssh: ssh, prefersTerminal: prefersTerminal, tty: false) == .unavailable)
    }

    @Test
    func overSshWithoutTerminalIsUnavailable() {
        // `ssh mac 'sudo -A true'` without -t: no tty, and the screen is not ours.
        #expect(choose(gui: true, ssh: true, prefersTerminal: false, tty: false) == .unavailable)
    }

    @Test
    func noScreenButTerminalAsksInTerminal() {
        #expect(choose(gui: false, ssh: false, prefersTerminal: false, tty: true) == .terminal)
    }
}
