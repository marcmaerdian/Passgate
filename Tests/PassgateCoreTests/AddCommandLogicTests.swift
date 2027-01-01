//
//  Passgate
//
//  Created by Marc Märdian on 29.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

import Foundation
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
    func everythingSet() throws {
        let facts = try #require(ServerFacts.parse("""
            pg-arch=x86_64
            pg-os=Ubuntu 24.04.1 LTS
            pg-unlink=yes
            pg-dropins=yes
            pg-ours=yes
            """))
        #expect(facts == ServerFacts(
            machine: "x86_64", distribution: "Ubuntu 24.04.1 LTS",
            replacesStaleSockets: true, readsDropIns: true, hasPassgateDropIn: true
        ))
        #expect(facts.architecture == .x86_64)
    }

    @Test
    func loginNoiseAroundIsIgnored() throws {
        let output = "Welcome!\npg-arch=aarch64\n*** System restart required ***\npg-os=Debian GNU/Linux 12 (bookworm)\n"
        let facts = try #require(ServerFacts.parse(output))
        #expect(facts.machine == "aarch64")
        #expect(facts.distribution == "Debian GNU/Linux 12 (bookworm)")
        #expect(!facts.replacesStaleSockets)
        #expect(!facts.readsDropIns)
        #expect(!facts.hasPassgateDropIn)
    }

    @Test
    func withoutOsRelease() throws {
        #expect(try #require(ServerFacts.parse("pg-arch=aarch64\n")).distribution == nil)
    }

    @Test
    func noArchitectureIsNil() {
        #expect(ServerFacts.parse("Welcome!\n") == nil)
    }

    @Test
    func unknownArchitectureHasNoHelper() throws {
        #expect(try #require(ServerFacts.parse("pg-arch=armv7l\n")).architecture == nil)
    }

    /// The probe really runs in sh and prints its markers.
    @Test
    func commandRunsInASh() throws {
        let output = try runSh(ServerFacts.command)
        #expect(ServerFacts.parse(output)?.architecture != nil)
    }
}

struct SSHDDropInTests {
    @Test
    func sudoCommandSurvivesTheRemoteShell() throws {
        let script = "echo 'a b' \"c\" $HOME"
        let command = SSHDDropIn.sudoCommand(script)
        #expect(command.hasPrefix("sudo sh -c '"))
        // The server's shell hands sh exactly the script.
        let echoed = try runSh(command.replacingOccurrences(of: "sudo sh -c", with: "printf %s"))
        #expect(echoed == script)
    }

    @Test
    func installChecksSshdBeforeReloading() throws {
        let script = SSHDDropIn.installScript
        #expect(script.contains("'StreamLocalBindUnlink yes' > /etc/ssh/sshd_config.d/passgate.conf"))
        let check = try #require(script.range(of: "/usr/sbin/sshd -t"))
        let reload = try #require(script.range(of: "systemctl reload"))
        #expect(check.lowerBound < reload.lowerBound)
        #expect(script.hasPrefix("set -e"))
    }

    @Test
    func scriptsAreValidSh() throws {
        for script in [SSHDDropIn.installScript, SSHDDropIn.removeScript] {
            _ = try runSh("sh -n -c " + SSHDDropIn.shellQuoted(script))
        }
    }
}

/// Output of `/bin/sh -c command`; throws when it fails.
private func runSh(_ command: String) throws -> String {
    let process = Process()
    process.executableURL = URL(filePath: "/bin/sh")
    process.arguments = ["-c", command]
    let pipe = Pipe()
    process.standardOutput = pipe
    try process.run()
    let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    process.waitUntilExit()
    struct Failed: Error {}
    guard process.terminationStatus == 0 else { throw Failed() }
    return output
}
