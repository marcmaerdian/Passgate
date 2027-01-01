//
//  Passgate
//
//  Created by Marc Märdian on 29.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

import Foundation
import Testing
@testable import PassgateCore

struct HelperLocationTests {
    private let brewBinary = URL(filePath: "/opt/homebrew/Cellar/passgate/0.1.7/bin/passgate")
    private let checkout = URL(filePath: "/Users/jane/Passgate")

    private func folder(explicit: String? = nil, environment: String? = nil, existing: Set<String>) -> String {
        HelperLocation.folder(
            explicit: explicit,
            environment: environment,
            executable: brewBinary,
            currentDirectory: checkout,
            exists: { existing.contains($0.path(percentEncoded: false)) }
        ).path(percentEncoded: false)
    }

    @Test
    func homebrewShareFolderNextToTheBinary() {
        #expect(folder(existing: ["/opt/homebrew/Cellar/passgate/0.1.7/share/passgate"])
            == "/opt/homebrew/Cellar/passgate/0.1.7/share/passgate")
    }

    @Test
    func checkoutDistWithoutShareFolder() {
        #expect(folder(existing: []) == "/Users/jane/Passgate/dist")
    }

    @Test
    func explicitFolderWinsOverEverything() {
        #expect(folder(explicit: "/x", environment: "/y", existing: ["/opt/homebrew/Cellar/passgate/0.1.7/share/passgate"]) == "/x")
    }

    @Test
    func environmentWinsOverShareFolder() {
        #expect(folder(environment: "/y", existing: ["/opt/homebrew/Cellar/passgate/0.1.7/share/passgate"]) == "/y")
    }

    @Test
    func runningExecutableIsAbsolute() throws {
        let path = try #require(HelperLocation.runningExecutable()).path(percentEncoded: false)
        #expect(path.hasPrefix("/"))
    }

    @Test
    func launchAgentGetsTheStableHomebrewPath() {
        #expect(HelperLocation.stableProgramPath("/opt/homebrew/Cellar/passgate/0.1.7/bin/passgate")
            == "/opt/homebrew/opt/passgate/bin/passgate")
        #expect(HelperLocation.stableProgramPath("/usr/local/Cellar/passgate/0.1.7_1/bin/passgate")
            == "/usr/local/opt/passgate/bin/passgate")
    }

    @Test
    func otherPathsStayAsTheyAre() {
        #expect(HelperLocation.stableProgramPath("/Users/jane/.local/bin/passgate") == "/Users/jane/.local/bin/passgate")
        #expect(HelperLocation.stableProgramPath("/opt/homebrew/Cellar/passgate/0.1.7/libexec/passgate")
            == "/opt/homebrew/Cellar/passgate/0.1.7/libexec/passgate")
    }
}
