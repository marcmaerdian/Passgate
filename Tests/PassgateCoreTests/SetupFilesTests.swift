//
//  Passgate
//
//  Created by Marc Märdian on 29.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

import Foundation
import Testing
@testable import PassgateCore

struct MarkedBlockTests {
    private let config = "Host web\n    User jane\n"

    @Test
    func appendsBlockWithEmptyLineBefore() {
        let result = MarkedBlock.insert("Host a\n    X y", into: config)
        #expect(result == "Host web\n    User jane\n\n# >>> passgate >>>\nHost a\n    X y\n# <<< passgate <<<\n")
    }

    @Test
    func insertIsIdempotent() {
        let once = MarkedBlock.insert("one", into: config)
        #expect(MarkedBlock.insert("one", into: once) == once)
    }

    @Test
    func insertReplacesOldBlockInPlace() {
        let old = "a\n# >>> passgate >>>\nold\n# <<< passgate <<<\nb\n"
        #expect(MarkedBlock.insert("new", into: old) == "a\n# >>> passgate >>>\nnew\n# <<< passgate <<<\nb\n")
    }

    @Test
    func removeRestoresTheOriginal() {
        let inserted = MarkedBlock.insert("Host a", into: config)
        #expect(MarkedBlock.remove(from: inserted) == config)
    }

    @Test
    func removeKeepsLinesAfterTheBlock() {
        let text = "a\n# >>> passgate >>>\nx\n# <<< passgate <<<\nb\n"
        #expect(MarkedBlock.remove(from: text) == "a\nb\n")
    }

    @Test
    func removeWithoutBlockChangesNothing() {
        #expect(MarkedBlock.remove(from: config) == config)
    }

    @Test
    func beginWithoutEndIsNotABlock() {
        // A broken file must not be cut off at the begin marker.
        let broken = "a\n# >>> passgate >>>\nb\nc\n"
        #expect(!MarkedBlock.contains(broken))
        #expect(MarkedBlock.remove(from: broken) == broken)
    }

    @Test
    func emptyFile() {
        let result = MarkedBlock.insert("x", into: "")
        #expect(result == "# >>> passgate >>>\nx\n# <<< passgate <<<\n")
        #expect(MarkedBlock.remove(from: result) == "")
    }

    @Test
    func fileWithoutFinalLineBreak() {
        let result = MarkedBlock.insert("x", into: "a")
        #expect(result == "a\n\n# >>> passgate >>>\nx\n# <<< passgate <<<\n")
    }
}

struct SetupFilesTests {
    @Test
    func plistMatchesTheTemplateInTheRepo() throws {
        let template = URL(filePath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Support/LaunchAgent.plist.template")
        let expected = try String(contentsOf: template, encoding: .utf8)
            .replacingOccurrences(of: "__PASSGATE__", with: "/Users/jane/.local/bin/passgate")
            .replacingOccurrences(of: "__SOCKET__", with: "/Users/jane/.passgate/agent.sock")
            .replacingOccurrences(of: "__LOG__", with: "/Users/jane/Library/Logs/passgate-agent.log")
        let generated = SetupFiles.launchAgentPlist(
            program: "/Users/jane/.local/bin/passgate",
            socketPath: "/Users/jane/.passgate/agent.sock",
            logPath: "/Users/jane/Library/Logs/passgate-agent.log"
        )
        #expect(generated == expected)
    }

    @Test
    func plistIsValidPropertyList() throws {
        let text = SetupFiles.launchAgentPlist(program: "/a & b/passgate", socketPath: "/s", logPath: "/l")
        let plist = try PropertyListSerialization.propertyList(from: Data(text.utf8), format: nil) as? [String: Any]
        #expect(plist?["Label"] as? String == SetupFiles.agentLabel)
        #expect((plist?["ProgramArguments"] as? [String]) == ["/a & b/passgate", "agent"])
        let listeners = (plist?["Sockets"] as? [String: Any])?["Listeners"] as? [String: Any]
        #expect(listeners?["SockPathMode"] as? Int == 0o600)
    }

    @Test
    func sshBlockNamesOnlyTheGivenHosts() {
        let block = SetupFiles.sshConfigBlock(hosts: ["int-web", "int-db"], macSocketPath: "/Users/jane/.passgate/agent.sock")
        #expect(block.contains("Host int-web int-db\n"))
        #expect(block.contains("RemoteForward /tmp/passgate-%r.sock /Users/jane/.passgate/agent.sock"))
        #expect(!block.contains("Host *"))
    }

    @Test
    func sshBlockQuotesPathWithSpaces() {
        let block = SetupFiles.sshConfigBlock(hosts: ["a"], macSocketPath: "/Users/Jane Doe/.passgate/agent.sock")
        #expect(block.contains("\"/Users/Jane Doe/.passgate/agent.sock\""))
    }

    @Test
    func shellBlockOnlyActsWhenTheHelperExists() {
        #expect(SetupFiles.remoteShellBlock.contains("if [ -x \"$HOME/.local/bin/passgate-remote\" ]"))
        #expect(SetupFiles.remoteShellBlock.contains("alias sudo='sudo -A'"))
    }

    @Test(arguments: [
        ("x86_64", HelperArchitecture.x86_64),
        ("x86_64\n", .x86_64),
        ("amd64", .x86_64),
        ("aarch64", .aarch64),
        ("arm64", .aarch64),
    ])
    func architectureFromUname(_ machine: String, _ expected: HelperArchitecture) {
        #expect(HelperArchitecture(unameMachine: machine) == expected)
    }

    @Test
    func unknownArchitecture() {
        #expect(HelperArchitecture(unameMachine: "riscv64") == nil)
        #expect(HelperArchitecture.aarch64.fileName == "passgate-remote-linux-aarch64")
    }
}

struct RemoteOutputTests {
    private let hash = String(repeating: "ab", count: 32)

    @Test
    func fileContentIgnoresNoiseFromBashrc() {
        let output = "Welcome!\nPASSGATE_FILE_BEGIN\nalias ll='ls -l'\n\nPASSGATE_FILE_END\n"
        #expect(RemoteOutput.fileContent(output) == "alias ll='ls -l'\n")
    }

    @Test
    func fileWithoutFinalLineBreak() {
        // `cat` prints "x" without \n, the extra echo ends that line.
        #expect(RemoteOutput.fileContent("PASSGATE_FILE_BEGIN\nx\nPASSGATE_FILE_END\n") == "x\n")
    }

    @Test
    func emptyFile() {
        #expect(RemoteOutput.fileContent("PASSGATE_FILE_BEGIN\n\nPASSGATE_FILE_END\n") == "")
    }

    @Test
    func missingMarkersAreNoContent() {
        #expect(RemoteOutput.fileContent("cat: .bashrc: Permission denied\n") == nil)
    }

    @Test
    func existsNeedsTheMarkerOnItsOwnLine() {
        #expect(RemoteOutput.exists("motd\nPASSGATE_FILE_EXISTS\n"))
        #expect(!RemoteOutput.exists("yes\n"))
    }

    @Test
    func checksumForThePath() {
        let output = "banner line\n\(hash)  .local/bin/passgate-remote.new\n"
        #expect(RemoteOutput.sha256(output, path: ".local/bin/passgate-remote.new") == hash)
    }

    @Test
    func checksumLineMustLookLikeOne() {
        #expect(ChecksumLine.sha256("not-a-hash  file") == nil)
        #expect(ChecksumLine.sha256(hash.uppercased() + "  f") == hash)
    }
}
