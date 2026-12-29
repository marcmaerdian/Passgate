//
//  Passgate
//
//  Created by Marc Märdian on 29.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

import Foundation
import Testing
@testable import PassgateCore

struct SSHConfigCheckTests {
    private let socket = "/Users/jane/.passgate/agent.sock"

    private func block(_ pattern: String) -> String {
        MarkedBlock.insert(SetupFiles.sshConfigBlock(hosts: [pattern], macSocketPath: socket), into: "")
    }

    /// Runs the real `ssh -G` against a config written to a temporary file.
    private func findings(_ pattern: String, config: String) throws -> [SSHConfigCheck.Finding] {
        let file = FileManager.default.temporaryDirectory.appending(path: "passgate-test-\(UUID().uuidString)")
        try Data(config.utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let dump = try #require(SSHConfigCheck.configDump(name: SSHConfigCheck.example(for: pattern), configFile: file))
        return SSHConfigCheck.findings(pattern: pattern, dump: dump, macSocketPath: socket)
    }

    @Test
    func exampleNameForWildcards() {
        #expect(SSHConfigCheck.example(for: "web*") == "webx")
        #expect(SSHConfigCheck.example(for: "db-??.example.com") == "db-xx.example.com")
        #expect(SSHConfigCheck.example(for: "web") == "web")
    }

    @Test
    func forwardIsFoundInADump() {
        let dump = "hostname web.example.com\nremoteforward /tmp/passgate-jane.sock \(socket)\n"
        #expect(SSHConfigCheck.forwardsAgent(dump: dump, macSocketPath: socket))
        #expect(!SSHConfigCheck.forwardsAgent(dump: "hostname web.example.com\n", macSocketPath: socket))
    }

    @Test
    func knownHostWithForwardHasNoFindings() throws {
        let config = "Host web\n    HostName web.example.com\n\n" + block("web")
        #expect(try findings("web", config: config) == [])
    }

    @Test
    func clearAllForwardingsEarlierIsReported() throws {
        let config = "Host *\n    ClearAllForwardings yes\n\nHost web\n    HostName web.example.com\n\n" + block("web")
        #expect(try findings("web", config: config) == [.noForward(pattern: "web", example: "web")])
    }

    @Test
    func unknownAliasIsReported() throws {
        #expect(try findings("wbe", config: block("wbe")) == [.unknownHost(pattern: "wbe")])
    }

    @Test
    func wildcardIsNotReportedAsUnknown() throws {
        #expect(try findings("web*", config: block("web*")) == [])
    }

    @Test
    func hostFromAnIncludeIsKnown() throws {
        let included = FileManager.default.temporaryDirectory.appending(path: "passgate-include-\(UUID().uuidString)")
        try Data("Host web01\n    HostName 10.0.0.1\n".utf8).write(to: included)
        defer { try? FileManager.default.removeItem(at: included) }
        let config = "Include \(included.path(percentEncoded: false))\n\n" + block("web01")
        #expect(try findings("web01", config: config) == [])
    }
}

struct SetupPathTests {
    @Test
    func homeOverrideForTests() {
        #expect(SetupFiles.home(environment: ["PASSGATE_HOME": "/tmp/h"]).path(percentEncoded: false) == "/tmp/h/")
        #expect(SetupFiles.home(environment: [:]) == FileManager.default.homeDirectoryForCurrentUser)
        #expect(SetupFiles.home(environment: ["PASSGATE_HOME": ""]) == FileManager.default.homeDirectoryForCurrentUser)
    }

    @Test
    func linkedConfigIsEditedAtItsTarget() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "passgate-link-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let target = folder.appending(path: "dotfiles-ssh-config")
        try Data("Host web\n".utf8).write(to: target)
        let link = folder.appending(path: "config")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        let plain = folder.appending(path: "plain")
        try Data().write(to: plain)

        #expect(SetupFiles.followingLink(link).resolvingSymlinksInPath() == target.resolvingSymlinksInPath())
        #expect(SetupFiles.followingLink(plain) == plain)
        #expect(SetupFiles.followingLink(folder.appending(path: "missing")) == folder.appending(path: "missing"))
    }
}
