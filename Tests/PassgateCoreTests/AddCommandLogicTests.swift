//
//  Passgate
//
//  Created by Marc Märdian on 29.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

import Testing
@testable import PassgateCore

struct ForwardedHostsTests {
    private let socket = "/Users/jane/.passgate/agent.sock"

    private func config(_ hosts: [String]) -> String {
        "Host web\n    HostName web.example.com\n\n"
            + MarkedBlock.insert(SetupFiles.sshConfigBlock(hosts: hosts, macSocketPath: socket), into: "")
    }

    @Test
    func readsTheHostsOfTheBlock() {
        #expect(ForwardedHosts.read(from: config(["web", "db"])) == ["web", "db"])
        #expect(ForwardedHosts.read(from: "Host web\n    HostName web.example.com\n") == [])
        #expect(ForwardedHosts.read(from: "") == [])
    }

    @Test
    func addKeepsOrderAndDoesNotRepeat() {
        #expect(ForwardedHosts.adding("db", to: ["web"]) == ["web", "db"])
        #expect(ForwardedHosts.adding("web", to: ["web", "db"]) == ["web", "db"])
        #expect(ForwardedHosts.adding("web", to: []) == ["web"])
    }

    @Test
    func removeLeavesTheOthers() {
        #expect(ForwardedHosts.removing("web", from: ["web", "db"]) == ["db"])
        #expect(ForwardedHosts.removing("web", from: ["web"]) == [])
        #expect(ForwardedHosts.removing("other", from: ["web"]) == ["web"])
    }

    @Test
    func roundTripThroughTheBlock() {
        let added = ForwardedHosts.adding("db", to: ForwardedHosts.read(from: config(["web"])))
        #expect(ForwardedHosts.read(from: config(added)) == ["web", "db"])
    }
}

struct ChangePlanTests {
    @Test
    func rowsAreAligned() {
        let text = ChangePlan.section("On this Mac", [
            .init("~/.ssh/config", "add web"),
            .init("LaunchAgent", "agent already running"),
        ])
        #expect(text == """
            On this Mac
              ~/.ssh/config  add web
              LaunchAgent    agent already running
            """)
    }

    @Test
    func onlyYesIsYes() {
        #expect(ChangePlan.isYes("y"))
        #expect(ChangePlan.isYes(" Yes "))
        #expect(!ChangePlan.isYes(""))
        #expect(!ChangePlan.isYes("n"))
        #expect(!ChangePlan.isYes(nil))
        #expect(!ChangePlan.isYes("ja"))
    }
}

struct ServerFactsTests {
    @Test
    func architectureAndDistribution() throws {
        let facts = try #require(ServerFacts.parse("x86_64\nUbuntu 24.04.1 LTS\n"))
        #expect(facts.machine == "x86_64")
        #expect(facts.distribution == "Ubuntu 24.04.1 LTS")
    }

    @Test
    func loginNoiseBeforeIsSkipped() throws {
        let facts = try #require(ServerFacts.parse("Welcome!\n\naarch64\nDebian GNU/Linux 12 (bookworm)\n"))
        #expect(facts.machine == "aarch64")
        #expect(facts.distribution == "Debian GNU/Linux 12 (bookworm)")
    }

    @Test
    func withoutOsRelease() throws {
        let facts = try #require(ServerFacts.parse("aarch64\n"))
        #expect(facts.distribution == nil)
    }

    @Test
    func unknownArchitectureIsNil() {
        #expect(ServerFacts.parse("armv7l\nRaspbian\n") == nil)
    }
}
