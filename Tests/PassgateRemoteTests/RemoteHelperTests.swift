//
//  Passgate
//
//  Created by Marc Märdian on 29.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

import Darwin
import Foundation
import Testing
@testable import PassgateRemote
@testable import PassgateWire

struct ParentProcessTests {
    @Test
    func startTimeIsField22() {
        // Real line from Linux, shortened after field 22 (starttime 4242).
        let line = "1234 (sudo) S 1000 1234 1000 34816 1234 4194560 100 0 0 0 0 0 0 0 20 0 1 0 4242 9000000 300"
        #expect(ParentProcess.startTime(fromStat: line) == 4242)
    }

    @Test
    func programNameWithSpacesAndParentheses() {
        // A program can be called ") S 1 2 3" — counting must start after the last ")".
        let line = "77 (evil) S 1 2 3) R 1 77 77 0 -1 4194560 0 0 0 0 0 0 0 0 20 0 1 0 999 1 1"
        #expect(ParentProcess.startTime(fromStat: line) == 999)
    }

    @Test
    func brokenStatLine() {
        #expect(ParentProcess.startTime(fromStat: "nonsense") == nil)
        #expect(ParentProcess.startTime(fromStat: "1 (x) S 1 2") == nil)
    }

    @Test
    func commandLineFromProc() {
        let bytes = Array("sudo\0-A\0systemctl\0restart\0nginx\0".utf8)
        #expect(ParentProcess.parseCommandLine(bytes) == "sudo -A systemctl restart nginx")
    }

    @Test
    func emptyCommandLine() {
        #expect(ParentProcess.parseCommandLine([]) == nil)
    }
}

struct AttemptStoreTests {
    @Test
    func firstCallIsOne() {
        #expect(AttemptStore.next(after: nil, at: 1000) == 1)
    }

    @Test
    func repeatWithinWindowCounts() {
        #expect(AttemptStore.next(after: (2, 1000), at: 1000 + 60) == 3)
    }

    @Test
    func afterWindowStartsAgain() {
        #expect(AttemptStore.next(after: (2, 1000), at: 1000 + AttemptStore.window + 1) == 1)
    }

    @Test
    func futureMarkerDoesNotCount() {
        #expect(AttemptStore.next(after: (2, 2000), at: 1000) == 1)
    }

    @Test
    func parsesMarker() {
        #expect(AttemptStore.parseMarker("3 1767000000").map { [$0.count, $0.time] } == [3, 1_767_000_000])
        #expect(AttemptStore.parseMarker("0 1") == nil)
        #expect(AttemptStore.parseMarker("hunter2") == nil)
    }

    @Test
    func countsAcrossCallsOnDisk() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "passgate-remote-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        var clock = 5000
        let store = AttemptStore(directory: folder.path(percentEncoded: false), now: { clock })
        let sudo = ParentProcess(pid: 42, startTime: 7)

        #expect(store.nextAttempt(for: sudo) == 1)
        clock += 10
        #expect(store.nextAttempt(for: sudo) == 2)
        #expect(store.nextAttempt(for: ParentProcess(pid: 43, startTime: 7)) == 1)
        clock += AttemptStore.window + 1
        #expect(store.nextAttempt(for: sudo) == 1)

        // The folder is private and holds only counts.
        let attributes = try FileManager.default.attributesOfItem(atPath: folder.path(percentEncoded: false))
        #expect((attributes[.posixPermissions] as? Int) == 0o700)
    }
}

struct RemoteFlowTests {
    @Test
    func passwordIsHandedOver() {
        #expect(RemoteFlow.step(after: .reply(.password([1]))) == .handOver)
    }

    @Test
    func macWithoutScreenFallsBackToTerminal() {
        #expect(RemoteFlow.step(after: .reply(.declined(.noSession))) == .askTerminal)
    }

    @Test(arguments: [PassgateExit.cancelled, .timedOut, .internalError, .protocolMismatch])
    func declineEndsWithItsCode(_ exit: PassgateExit) {
        #expect(RemoteFlow.step(after: .reply(.declined(exit))) == .exit(exit))
    }

    @Test
    func noAgentFallsBackToTerminal() {
        #expect(RemoteFlow.step(after: .unreachable) == .askTerminal)
        #expect(RemoteFlow.step(after: .broken(.badMagic)) == .askTerminal)
    }

    @Test
    func timeoutDoesNotAskAgain() {
        #expect(RemoteFlow.step(after: .timedOut) == .exit(.timedOut))
    }

    @Test
    func socketPathMatchesTheSSHConfig() {
        // `RemoteForward /tmp/passgate-%r.sock …`, %r is the remote user.
        #expect(AgentClient.socketPath(for: "jane") == "/tmp/passgate-jane.sock")
    }
}

/// The client against a fake agent on a real Unix socket.
struct AgentClientTests {
    /// Listens on a fresh socket, answers one connection with `reply` and records the request.
    private final class FakeAgent: @unchecked Sendable {
        let path: String
        private let listener: Int32
        private(set) var received: WireMessage?
        private let done = DispatchSemaphore(value: 0)

        init(reply: [UInt8]) throws {
            path = FileManager.default.temporaryDirectory
                .appending(path: "pg-\(UInt32.random(in: 0...UInt32.max)).sock").path(percentEncoded: false)
            listener = socket(AF_UNIX, SOCK_STREAM, 0)
            var address = sockaddr_un()
            address.sun_family = sa_family_t(AF_UNIX)
            withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: Array(path.utf8)) }
            let bound = withUnsafePointer(to: &address) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    bind(listener, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
                }
            }
            try #require(bound == 0)
            try #require(Darwin.listen(listener, 1) == 0)

            let listener = listener
            Thread.detachNewThread { [self] in
                let connection = accept(listener, nil, nil)
                if let frame = try? FileDescriptorIO.readFrame(from: connection) {
                    received = try? WireFormat.decode(frame: frame)
                }
                _ = FileDescriptorIO.writeAll(reply, to: connection)
                close(connection)
                done.signal()
            }
        }

        func finish() {
            done.wait()
            close(listener)
            unlink(path)
        }
    }

    private let request = WireRequest(prompt: "[sudo] password for jane: ", user: "jane", command: "sudo -A id", serverName: "web01", attempt: 1)

    @Test
    func getsPassword() throws {
        let agent = try FakeAgent(reply: try WireFormat.encode(.password(Array("hunter2".utf8))))
        let result = AgentClient.exchange(request, socketPath: agent.path)
        agent.finish()
        #expect(result == .reply(.password(Array("hunter2".utf8))))
        #expect(agent.received == .request(request))
    }

    @Test
    func getsDecline() throws {
        let agent = try FakeAgent(reply: try WireFormat.encode(.declined(.cancelled)))
        let result = AgentClient.exchange(request, socketPath: agent.path)
        agent.finish()
        #expect(result == .reply(.declined(.cancelled)))
    }

    @Test
    func garbageIsBroken() throws {
        let agent = try FakeAgent(reply: Array("hunter2\n".utf8))
        let result = AgentClient.exchange(request, socketPath: agent.path)
        agent.finish()
        #expect(result == .broken(.badMagic))
    }

    /// A socket file nobody listens on, like the one a dropped ssh session leaves behind.
    private func deadSocket() -> String {
        let path = "/tmp/pg-dead-\(getpid()).sock"
        unlink(path)
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: Array(path.utf8)) }
        let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        _ = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(descriptor, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        close(descriptor)  // bound, never listening, closed: the file stays
        return path
    }

    @Test
    func leftOverSocketIsStale() {
        let path = deadSocket()
        defer { unlink(path) }
        #expect(AgentClient.isOwnSocket(path))
        #expect(AgentClient.exchange(request, socketPath: path) == .stale)
        #expect(RemoteFlow.step(after: .stale) == .askTerminal)
    }

    @Test
    func staleSocketMessageSaysWhatToDo() {
        let removed = RemoteFlow.staleSocketLines(path: "/tmp/passgate-jane.sock", removed: true)
        #expect(removed.first == "could not reach your Mac: /tmp/passgate-jane.sock was left behind by an earlier ssh session.")
        #expect(removed.contains("Removed it. Log out and in again, and sudo asks on your Mac."))
        #expect(RemoteFlow.staleSocketLines(path: "/tmp/passgate-jane.sock", removed: false)
            .contains("Remove it (rm /tmp/passgate-jane.sock), then log out and in again."))
    }

    @Test
    func missingSocketIsUnreachable() {
        #expect(AgentClient.exchange(request, socketPath: "/tmp/passgate-does-not-exist.sock") == .unreachable)
    }

    @Test
    func regularFileIsNotTrusted() throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "pg-not-a-socket-\(getpid())")
        try Data().write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        #expect(!AgentClient.isOwnSocket(file.path(percentEncoded: false)))
    }
}
