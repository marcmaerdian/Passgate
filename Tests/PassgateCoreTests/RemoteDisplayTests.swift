//
//  Passgate
//
//  Created by Marc Märdian on 29.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

import Darwin
import Testing
@testable import PassgateCore

struct RemoteDisplayTests {
    private let web = SSHHost(destination: "web", hostname: "web.example.com", user: "jane", port: 22)

    @Test
    func sshHostIsVerifiedAndShownBig() {
        let display = RemoteDisplay.make(origin: .ssh(web), serverName: "web", policy: HostPolicy())
        #expect(display.hostTitle == "web")
        #expect(display.hostDetail == "jane@web.example.com")
        #expect(display.isVerified)
        #expect(!display.isProduction)
        #expect(display.serverClaim == nil)
    }

    @Test
    func shortServerNameMatchesFullHostname() {
        let host = SSHHost(destination: "w", hostname: "web01.example.com", user: nil, port: nil)
        let display = RemoteDisplay.make(origin: .ssh(host), serverName: "WEB01", policy: HostPolicy())
        #expect(display.serverClaim == nil)
    }

    @Test
    func differentServerNameIsShownAsClaim() {
        // The server may say anything about itself. It is shown, never used as the host.
        let display = RemoteDisplay.make(origin: .ssh(web), serverName: "prod-db", policy: HostPolicy())
        #expect(display.hostTitle == "web")
        #expect(display.serverClaim == "prod-db")
    }

    @Test
    func serverNameIsSanitized() {
        let display = RemoteDisplay.make(origin: .ssh(web), serverName: "evil\u{202E}name\n", policy: HostPolicy())
        #expect(display.serverClaim == "evilname")
    }

    @Test
    func productionComesFromThePolicyOnTheMac() {
        let policy = HostPolicy(productionPatterns: ["web"])
        #expect(RemoteDisplay.make(origin: .ssh(web), serverName: nil, policy: policy).isProduction)
    }

    @Test
    func unresolvedIsNotVerified() {
        let display = RemoteDisplay.make(origin: .sshUnresolved(destination: "web"), serverName: nil, policy: HostPolicy())
        #expect(display.hostTitle == "web")
        #expect(!display.isVerified)
    }

    @Test
    func notSSHIsNotVerified() {
        let display = RemoteDisplay.make(origin: .notSSH(executable: "/usr/bin/nc"), serverName: "web", policy: HostPolicy())
        #expect(display.hostTitle == "Unknown sender")
        #expect(display.hostDetail.contains("/usr/bin/nc"))
        #expect(!display.isVerified)
    }

    // MARK: - Live peer lookup on a socket pair

    @Test
    func peerOfSocketPairIsThisProcess() throws {
        var pair: [Int32] = [0, 0]
        try #require(socketpair(AF_UNIX, SOCK_STREAM, 0, &pair) == 0)
        defer { close(pair[0]); close(pair[1]) }

        #expect(SSHPeer.peerPID(of: pair[0]) == getpid())
        #expect(SSHPeer.peerUID(of: pair[0]) == getuid())
    }

    @Test
    func testRunnerIsNotSSH() {
        guard case .notSSH(let executable) = SSHPeer.origin(ofPeer: getpid()) else {
            Issue.record("expected notSSH")
            return
        }
        #expect(executable != nil)
    }

    @Test(arguments: [
        ("/usr/bin/ssh", true),
        ("/opt/homebrew/bin/ssh", true),
        ("/usr/bin/sshd", false),
        ("/usr/bin/ssh-agent", false),
        ("/bin/sh", false),
    ])
    func recognisesSSH(_ path: String, _ expected: Bool) {
        #expect(SSHPeer.isSSH(executablePath: path) == expected)
    }
}
