//
//  Passgate
//
//  Created by Marc Märdian on 28.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

import Darwin
import Foundation
import Testing
@testable import PassgateCore

struct ProcessTableTests {
    // MARK: - Live, against the test process itself

    @Test
    func parentOfOwnProcess() {
        #expect(ProcessTable.parentPID(of: getpid()) == getppid())
    }

    @Test
    func executablePathOfOwnProcess() throws {
        let path = try #require(ProcessTable.executablePath(of: getpid()))
        #expect(path.hasPrefix("/"))
        #expect(FileManager.default.isExecutableFile(atPath: path))
    }

    @Test
    func argumentsOfOwnProcess() throws {
        let arguments = try #require(ProcessTable.arguments(of: getpid()))
        #expect(arguments == CommandLine.arguments)
    }

    @Test
    func psReadsOwnCommandLine() throws {
        let line = try #require(ProcessTable.commandLineViaPS(of: getpid()))
        #expect(line.hasPrefix(CommandLine.arguments[0]))
    }

    @Test
    func psReadsRootProcessWhereTheKernelRefuses() {
        // launchd runs as root: the direct way gives nothing, setuid ps gets it.
        #expect(ProcessTable.arguments(of: 1) == nil)
        #expect(ProcessTable.commandLineViaPS(of: 1) == "/sbin/launchd")
    }

    @Test
    func psGivesNilForUnknownPid() {
        #expect(ProcessTable.commandLineViaPS(of: 99_999_999) == nil)
    }

    @Test
    func unknownPidGivesNil() {
        #expect(ProcessTable.parentPID(of: 99_999_999) == nil)
        #expect(ProcessTable.executablePath(of: 99_999_999) == nil)
        #expect(ProcessTable.arguments(of: 99_999_999) == nil)
    }

    // MARK: - Parsing hand-made KERN_PROCARGS2 buffers

    /// argc, executable path, padding, arguments, then environment like the kernel lays it out.
    private func buffer(argc: Int32, path: String, padding: Int, arguments: [String]) -> [UInt8] {
        var bytes = withUnsafeBytes(of: argc) { Array($0) }
        bytes += Array(path.utf8) + [0]
        bytes += Array(repeating: 0, count: padding)
        for argument in arguments { bytes += Array(argument.utf8) + [0] }
        bytes += Array("HOME=/var/root".utf8) + [0]
        return bytes
    }

    @Test
    func parsesArguments() {
        let bytes = buffer(argc: 3, path: "/usr/bin/sudo", padding: 5, arguments: ["sudo", "-A", "ls"])
        #expect(ProcessTable.parseArguments(bytes) == ["sudo", "-A", "ls"])
    }

    @Test
    func environmentIsNotPartOfArguments() {
        let bytes = buffer(argc: 1, path: "/usr/bin/sudo", padding: 0, arguments: ["sudo"])
        #expect(ProcessTable.parseArguments(bytes) == ["sudo"])
    }

    @Test
    func emptyArgumentIsKept() {
        let bytes = buffer(argc: 3, path: "/bin/echo", padding: 2, arguments: ["echo", "", "x"])
        #expect(ProcessTable.parseArguments(bytes) == ["echo", "", "x"])
    }

    @Test(arguments: [
        [UInt8](),
        [1, 0, 0],                       // shorter than argc itself
        [0, 0, 0, 0, 0x2F, 0],           // argc 0
        [2, 0, 0, 0, 0x2F, 0, 0x61, 0],  // claims 2 arguments, has 1
    ])
    func brokenBuffersGiveNil(_ bytes: [UInt8]) {
        #expect(ProcessTable.parseArguments(bytes) == nil)
    }
}
