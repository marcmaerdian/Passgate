//
//  Passgate
//
//  Created by Marc Märdian on 28.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

import Testing
@testable import PassgateCore

struct PasswordRequestTests {
    @Test
    func standardPromptUsesCurrentUser() {
        let request = PasswordRequest(prompt: "Password:", currentUser: "marc")
        #expect(request.promptText == "Password:")
        #expect(request.user == "marc")
        #expect(request.attempt == 1)
    }

    @Test
    func customPromptWithUserNameIsRead() {
        let request = PasswordRequest(prompt: "[sudo] password for admin: ", currentUser: "marc")
        #expect(request.user == "admin")
        #expect(request.promptText == "[sudo] password for admin:")
    }

    @Test
    func userNameMatchIgnoresCase() {
        let request = PasswordRequest(prompt: "Password for deploy.bot:", currentUser: "marc")
        #expect(request.user == "deploy.bot")
    }

    @Test(arguments: [
        "password for Apple ID:",           // space in the name
        "password for <script>:",           // characters an account name cannot have
        "Enter the password for your Mac:", // no colon right after one name
    ])
    func oddNamesFallBackToCurrentUser(_ prompt: String) {
        #expect(PasswordRequest(prompt: prompt, currentUser: "marc").user == "marc")
    }

    @Test
    func missingPromptIsAllowed() {
        let request = PasswordRequest(prompt: nil, currentUser: "marc")
        #expect(request.promptText == nil)
        #expect(request.user == "marc")
    }

    @Test
    func emptyPromptBecomesNil() {
        #expect(PasswordRequest(prompt: "", currentUser: "marc").promptText == nil)
    }

    @Test
    func userNameIsReadFromTheCleanedText() {
        // A newline between "for" and the name must not hide or fake the name.
        let request = PasswordRequest(prompt: "password for\nroot:", currentUser: "marc")
        #expect(request.user == "root")
        #expect(request.promptText == "password for root:")
    }

    @Test(arguments: [(0, 1), (-3, 1), (1, 1), (2, 2), (3, 3)])
    func attemptStartsAtOne(_ given: Int, _ expected: Int) {
        #expect(PasswordRequest(prompt: nil, currentUser: "marc", attempt: given).attempt == expected)
    }
}
