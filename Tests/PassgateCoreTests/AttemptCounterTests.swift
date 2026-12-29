//
//  Passgate
//
//  Created by Marc Märdian on 28.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

import Foundation
import Testing
@testable import PassgateCore

/// Every test gets its own empty folder and its own clock, so tests can run in parallel.
/// A class, so `deinit` can delete the folder after each test.
final class AttemptCounterTests {
    /// A clock the test moves forward by hand.
    final class FakeClock {
        var now = Date(timeIntervalSince1970: 1_767_000_000)
    }

    let directory = FileManager.default.temporaryDirectory
        .appending(path: "passgate-tests-\(UUID().uuidString)")
    let clock = FakeClock()
    let sudo = ProcessIdentity(pid: 4242, startTime: 1_767_000_000_000_000)

    deinit {
        try? FileManager.default.removeItem(at: directory)
    }

    var counter: AttemptCounter {
        AttemptCounter(directory: directory, now: { [clock] in clock.now })
    }

    var markerFiles: [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false))) ?? []
    }

    @Test
    func firstCallIsOne() {
        #expect(counter.nextAttempt(for: sudo) == 1)
    }

    @Test
    func repeatedCallsCountUp() {
        #expect(counter.nextAttempt(for: sudo) == 1)
        clock.now += 10
        #expect(counter.nextAttempt(for: sudo) == 2)
        clock.now += 10
        #expect(counter.nextAttempt(for: sudo) == 3)
    }

    @Test
    func afterTheWindowItStartsAgain() {
        #expect(counter.nextAttempt(for: sudo) == 1)
        clock.now += AttemptCounter.defaultWindow + 1
        #expect(counter.nextAttempt(for: sudo) == 1)
    }

    @Test
    func theWindowCountsFromTheLastCall() {
        // Three calls four minutes apart: each is within five minutes of the one before.
        #expect(counter.nextAttempt(for: sudo) == 1)
        clock.now += 4 * 60
        #expect(counter.nextAttempt(for: sudo) == 2)
        clock.now += 4 * 60
        #expect(counter.nextAttempt(for: sudo) == 3)
    }

    @Test
    func otherPidIsOne() {
        #expect(counter.nextAttempt(for: sudo) == 1)
        let otherSudo = ProcessIdentity(pid: 4243, startTime: sudo.startTime)
        #expect(counter.nextAttempt(for: otherSudo) == 1)
    }

    @Test
    func reusedPidWithOtherStartTimeIsOne() {
        #expect(counter.nextAttempt(for: sudo) == 1)
        let laterProcess = ProcessIdentity(pid: sudo.pid, startTime: sudo.startTime + 1)
        #expect(counter.nextAttempt(for: laterProcess) == 1)
    }

    @Test
    func clockMovedBackDoesNotCount() {
        #expect(counter.nextAttempt(for: sudo) == 1)
        clock.now -= 60
        #expect(counter.nextAttempt(for: sudo) == 1)
    }

    @Test
    func expiredMarkersAreCleanedUp() {
        _ = counter.nextAttempt(for: sudo)
        clock.now += AttemptCounter.defaultWindow + 1
        let otherSudo = ProcessIdentity(pid: 9999, startTime: 1)
        _ = counter.nextAttempt(for: otherSudo)
        #expect(markerFiles == ["attempt-9999-1"])
    }

    @Test
    func brokenMarkerCountsAsFirstCall() throws {
        _ = counter.nextAttempt(for: sudo)
        let file = try #require(markerFiles.first)
        try Data("garbage".utf8).write(to: directory.appending(path: file))
        #expect(counter.nextAttempt(for: sudo) == 1)
    }

    @Test
    func markerHoldsOnlyCountAndTimeAndIsPrivate() throws {
        _ = counter.nextAttempt(for: sudo)
        let file = directory.appending(path: try #require(markerFiles.first))

        let text = try String(contentsOf: file, encoding: .utf8)
        #expect(text == "1 \(clock.now.timeIntervalSince1970)")

        let attributes = try FileManager.default.attributesOfItem(atPath: file.path(percentEncoded: false))
        #expect((attributes[.posixPermissions] as? Int) == 0o600)
    }

    @Test
    func unwritableFolderStillReturnsOne() {
        // A path below a regular file can never be created.
        let blocker = directory.appending(path: "file")
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: blocker.path(percentEncoded: false), contents: Data())
        let broken = AttemptCounter(directory: blocker.appending(path: "sub"), now: { [clock] in clock.now })

        #expect(broken.nextAttempt(for: sudo) == 1)
        #expect(broken.nextAttempt(for: sudo) == 1)
    }
}
