//
//  Passgate
//
//  Created by Marc Märdian on 28.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

import Darwin
import Testing
@testable import PassgateCore

/// These talk to the real kernel. They use processes that always exist: this test process,
/// its parent, and launchd (PID 1, runs as root).
struct ProcessIdentityTests {
    @Test
    func ownProcessIsFound() throws {
        let identity = try #require(ProcessIdentity.of(pid: getpid()))
        #expect(identity.pid == getpid())
        #expect(identity.startTime > 0)
    }

    @Test
    func lookupIsStable() {
        #expect(ProcessIdentity.of(pid: getpid()) == ProcessIdentity.of(pid: getpid()))
    }

    @Test
    func parentIsFound() throws {
        let parent = try #require(ProcessIdentity.parent())
        #expect(parent.pid == getppid())
    }

    @Test
    func parentStartedBeforeUs() throws {
        let parent = try #require(ProcessIdentity.parent())
        let own = try #require(ProcessIdentity.of(pid: getpid()))
        #expect(parent.startTime <= own.startTime)
    }

    @Test
    func rootProcessIsFound() {
        // sudo runs as root, so lookups must work across users.
        #expect(ProcessIdentity.of(pid: 1) != nil)
    }

    @Test(arguments: [pid_t(-1), pid_t(99_999_999)])
    func unknownPidIsNil(_ pid: pid_t) {
        #expect(ProcessIdentity.of(pid: pid) == nil)
    }
}
