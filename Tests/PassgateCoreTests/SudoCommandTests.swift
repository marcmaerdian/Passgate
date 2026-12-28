//
//  Passgate
//
//  Created by Marc Märdian on 28.12.26.
//  Copyright © 2026 Marc Märdian Software Development. All rights reserved.
//

import Testing
@testable import PassgateCore

struct SudoCommandTests {
    @Test(arguments: [
        (["sudo", "brew", "upgrade"], "brew upgrade"),
        (["sudo", "-A", "brew", "upgrade"], "brew upgrade"),
        (["sudo", "-A", "-k", "whoami"], "whoami"),
        (["sudo", "-u", "admin", "whoami"], "whoami"),
        (["sudo", "-uadmin", "whoami"], "whoami"),
        (["sudo", "-Au", "admin", "whoami"], "whoami"),
        (["sudo", "-p", "Password:", "ls"], "ls"),
        (["sudo", "--user=admin", "ls"], "ls"),
        (["sudo", "--user", "admin", "ls"], "ls"),
        (["sudo", "-A", "--", "-weird-name"], "-weird-name"),
        // Options after the command belong to the command.
        (["sudo", "ls", "-la", "/var/root"], "ls -la /var/root"),
        (["/usr/bin/sudo", "-A", "launchctl", "kickstart", "-k", "system/com.example"],
         "launchctl kickstart -k system/com.example"),
    ])
    func commandIsFound(_ arguments: [String], _ expected: String) {
        #expect(SudoCommand.command(from: arguments) == expected)
    }

    @Test(arguments: [
        ["sudo"],
        ["sudo", "-v"],
        ["sudo", "-A", "-s"],
        ["sudo", "-u", "admin"],
        ["sudo", "--"],
        [],
    ])
    func noCommandIsNil(_ arguments: [String]) {
        #expect(SudoCommand.command(from: arguments) == nil)
    }

    @Test
    func commandIsCleaned() {
        let arguments = ["sudo", "echo", "a\nb\u{202E}c"]
        #expect(SudoCommand.command(from: arguments) == "echo a bc")
    }
}
