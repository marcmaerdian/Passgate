//
//  Passgate
//
//  Created by Marc Märdian on 29.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

import Darwin
import Foundation
import Testing
@testable import PassgateCore

struct SSHHostTests {
    private let dump = """
        host web
        user jane
        hostname web.example.com
        port 2222
        addressfamily any
        remoteforward /tmp/passgate-%r.sock /Users/jane/.passgate/agent.sock
        """

    @Test
    func parsesHostnameUserPort() {
        let host = SSHHost.parseConfigDump(dump, destination: "web")
        #expect(host == SSHHost(destination: "web", hostname: "web.example.com", user: "jane", port: 2222))
    }

    @Test
    func withoutHostnameThereIsNoHost() {
        #expect(SSHHost.parseConfigDump("user jane\nport 22", destination: "web") == nil)
    }

    @Test
    func firstValueWins() {
        let host = SSHHost.parseConfigDump("hostname a\nhostname b", destination: "x")
        #expect(host?.hostname == "a")
    }

    @Test
    func titleDropsUserPart() {
        let host = SSHHost(destination: "root@web", hostname: "web.example.com", user: "root", port: 22)
        #expect(host.title == "web")
    }

    @Test
    func titleOfURIIsHostname() {
        let host = SSHHost(destination: "ssh://root@web:22", hostname: "web.example.com", user: "root", port: 22)
        #expect(host.title == "web.example.com")
    }

    @Test
    func detailHidesDefaultPort() {
        let host = SSHHost(destination: "web", hostname: "web.example.com", user: "jane", port: 22)
        #expect(host.detail == "jane@web.example.com")
    }

    @Test
    func detailShowsOtherPort() {
        let host = SSHHost(destination: "web", hostname: "10.0.0.5", user: nil, port: 2222)
        #expect(host.detail == "10.0.0.5 port 2222")
    }

    // MARK: - Live

    @Test
    func realSSHResolvesAnAliasWithoutConnecting() throws {
        // `ssh -G` never connects. The temporary config makes the result independent of ~/.ssh.
        let config = FileManager.default.temporaryDirectory.appending(path: "passgate-test-ssh-config-\(getpid())")
        try "Host testalias\n    HostName 192.0.2.10\n    User tester\n    Port 2200\n"
            .write(to: config, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: config) }

        let invocation = try #require(SSHInvocation.parse(arguments: ["ssh", "-F", config.path(percentEncoded: false), "testalias"]))
        let host = SSHPeer.resolve(invocation, with: "/usr/bin/ssh")
        #expect(host == SSHHost(destination: "testalias", hostname: "192.0.2.10", user: "tester", port: 2200))
    }
}
