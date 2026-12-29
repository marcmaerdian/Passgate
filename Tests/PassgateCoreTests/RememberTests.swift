//
//  Passgate
//
//  Created by Marc Märdian on 29.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

import Foundation
import Testing
@testable import PassgateCore

/// Stands in for the Secure Enclave: "seals" by reversing the bytes, and opens only with an
/// approval, like the real one.
struct FakeSealer: SecretSealer {
    func seal(_ secret: [UInt8], boundTo label: String) throws -> SealedSecret {
        SealedSecret(keyBlob: Data(label.utf8), ephemeralKey: Data(), box: Data(secret.reversed()))
    }

    func open(_ sealed: SealedSecret, boundTo label: String, approval: TouchIDApproval?) throws -> [UInt8] {
        guard approval != nil, sealed.keyBlob == Data(label.utf8) else { throw RememberError.unusable }
        return Array(sealed.box.reversed())
    }
}

struct RememberKeyTests {
    @Test
    func keyComesFromTheMacsSSHView() throws {
        let host = SSHHost(destination: "web", hostname: "Web.Example.com", user: "jane", port: nil)
        let key = try #require(RememberKey(host))
        #expect(key.canonical == "jane@web.example.com:22")
    }

    @Test
    func noKeyWithoutUser() {
        #expect(RememberKey(SSHHost(destination: "web", hostname: "web", user: nil, port: nil)) == nil)
    }
}

struct RememberPlanTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let key = RememberKey(user: "jane", hostname: "web", port: 22)

    private func record(confirmed: Bool, handedAgo: TimeInterval, saved: Bool) -> RememberedPassword {
        var record = RememberedPassword(
            key: key, alias: "web", savedAt: now.addingTimeInterval(-3600),
            sealed: SealedSecret(keyBlob: Data(), ephemeralKey: Data(), box: Data())
        )
        record.confirmed = confirmed
        record.lastHandedAt = now.addingTimeInterval(-handedAgo)
        record.lastHandedWasSaved = saved
        return record
    }

    private func plan(_ record: RememberedPassword?, attempt: Int = 1, production: Bool = false, canRemember: Bool = true) -> RememberPlan {
        RememberPlan.make(record: record, attempt: attempt, isProduction: production, canRemember: canRemember, hostTitle: "web", now: now)
    }

    @Test
    func firstTimeOffersTicked() {
        let plan = plan(nil)
        #expect(plan.ask == .password)
        #expect(plan.offer == .init(label: "Remember for web on this Mac · Touch ID", startsChecked: true))
        #expect(plan.notice == nil)
    }

    @Test
    func productionIsOfferedButNeverTicked() {
        #expect(plan(nil, production: true).offer?.startsChecked == false)
    }

    @Test
    func noOfferWhenTheSenderIsNotVerified() {
        #expect(plan(nil, canRemember: false).offer == nil)
    }

    @Test
    func typedPasswordAcceptedIsConfirmedOnTheNextRequest() {
        let plan = plan(record(confirmed: false, handedAgo: 600, saved: false))
        #expect(plan.ask == .touchID)
        #expect(plan.change == .confirm)
    }

    @Test
    func aNewSudoRightAfterwardsAlsoConfirms() {
        // attempt 1 = a new sudo, so the previous one took the password.
        let plan = plan(record(confirmed: false, handedAgo: 5, saved: false))
        #expect(plan.ask == .touchID)
        #expect(plan.change == .confirm)
    }

    @Test
    func typedPasswordRejectedIsNeverKept() {
        let plan = plan(record(confirmed: false, handedAgo: 3, saved: false), attempt: 2)
        #expect(plan.ask == .password)
        #expect(plan.change == .delete)
        #expect(plan.notice == .wrongPassword)
        #expect(plan.offer?.startsChecked == true)
    }

    @Test
    func savedPasswordRejectedIsDeletedAndSaysSo() {
        let plan = plan(record(confirmed: true, handedAgo: 3, saved: true), attempt: 2)
        #expect(plan.change == .delete)
        #expect(plan.notice == .savedRejected)
        #expect(plan.offer == .init(label: "Remember the new password · Touch ID", startsChecked: true))
    }

    @Test
    func savedPasswordRejectedOnProductionOffersUnticked() {
        let plan = plan(record(confirmed: true, handedAgo: 3, saved: true), attempt: 2, production: true)
        #expect(plan.notice == .savedRejected)
        #expect(plan.offer?.startsChecked == false)
    }

    @Test
    func productionWithSavedPasswordUsesTouchID() {
        let plan = plan(record(confirmed: true, handedAgo: 9999, saved: true), production: true)
        #expect(plan.ask == .touchID)
        #expect(plan.change == .none)
    }

    @Test
    func aLateRetryIsNotARejection() {
        let plan = plan(record(confirmed: true, handedAgo: 120, saved: true), attempt: 2)
        #expect(plan.ask == .touchID)
        #expect(plan.change == .none)
    }
}

struct RememberStoreTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let key = RememberKey(user: "jane", hostname: "web.example.com", port: 22)

    private func store() -> RememberStore {
        let folder = FileManager.default.temporaryDirectory.appending(path: "passgate-remember-\(UUID().uuidString)")
        return RememberStore(directory: folder, sealer: FakeSealer())
    }

    @Test
    func saveThenOpenWithApproval() throws {
        let store = store()
        defer { try? FileManager.default.removeItem(at: store.directory) }
        try store.save(Array("hunter2".utf8), for: key, alias: "web", now: now)
        let record = try #require(store.record(for: key))
        #expect(!record.confirmed)
        #expect(!record.lastHandedWasSaved)

        let password = try store.open(for: key, approval: .forTesting(), now: now.addingTimeInterval(60))
        #expect(password == Array("hunter2".utf8))
        let used = try #require(store.record(for: key))
        #expect(used.lastHandedWasSaved)
        #expect(used.lastUsedAt == now.addingTimeInterval(60))
    }

    @Test
    func theFileHoldsNoPlainPassword() throws {
        let store = store()
        defer { try? FileManager.default.removeItem(at: store.directory) }
        try store.save(Array("hunter2".utf8), for: key, alias: "web", now: now)
        let file = store.file(for: key)
        let text = try String(contentsOf: file, encoding: .utf8)
        #expect(!text.contains("hunter2"))
        #expect(!file.lastPathComponent.contains("web"))
        let mode = try FileManager.default.attributesOfItem(atPath: file.path(percentEncoded: false))[.posixPermissions] as? Int
        #expect(mode == 0o600)
        let folderMode = try FileManager.default.attributesOfItem(atPath: store.directory.path(percentEncoded: false))[.posixPermissions] as? Int
        #expect(folderMode == 0o700)
    }

    @Test
    func confirmAndDelete() throws {
        let store = store()
        defer { try? FileManager.default.removeItem(at: store.directory) }
        try store.save(Array("x".utf8), for: key, alias: "web", now: now)
        store.apply(.confirm, for: key)
        #expect(store.record(for: key)?.confirmed == true)
        store.apply(.delete, for: key)
        #expect(store.record(for: key) == nil)
        #expect(store.all().isEmpty)
    }

    @Test
    func aFileMovedToAnotherHostDoesNotOpen() throws {
        let store = store()
        defer { try? FileManager.default.removeItem(at: store.directory) }
        try store.save(Array("x".utf8), for: key, alias: "web", now: now)
        let other = RememberKey(user: "jane", hostname: "db.example.com", port: 22)
        try FileManager.default.copyItem(at: store.file(for: key), to: store.file(for: other))
        #expect(store.record(for: other) == nil)
    }

    @Test
    func listIsSortedByAlias() throws {
        let store = store()
        defer { try? FileManager.default.removeItem(at: store.directory) }
        try store.save([1], for: RememberKey(user: "a", hostname: "z", port: 22), alias: "zeta", now: now)
        try store.save([1], for: RememberKey(user: "a", hostname: "y", port: 22), alias: "Alpha", now: now)
        #expect(store.all().map(\.alias) == ["Alpha", "zeta"])
    }
}

struct RememberedTableTests {
    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private func record(_ alias: String, host: String, used: Date?, confirmed: Bool = true) -> RememberedPassword {
        var record = RememberedPassword(
            key: RememberKey(user: "jane", hostname: host, port: 22), alias: alias,
            savedAt: Date(timeIntervalSince1970: 1_798_000_000),
            sealed: SealedSecret(keyBlob: Data(), ephemeralKey: Data(), box: Data())
        )
        record.lastUsedAt = used
        record.confirmed = confirmed
        return record
    }

    @Test
    func tableWithProductionMarker() {
        let text = RememberedTable.render(
            [
                record("web", host: "web.example.com", used: Date(timeIntervalSince1970: 1_798_600_000)),
                record("web-prd", host: "web-prd.example.com", used: nil, confirmed: false),
            ],
            isProduction: { $0.alias.hasSuffix("-prd") },
            calendar: utc
        )
        #expect(text == """
            HOST     LOGIN                     SAVED       LAST USED
            web      jane@web.example.com      2026-12-23  2026-12-30
            web-prd  jane@web-prd.example.com  2026-12-23  waiting for sudo  PRD

            \(RememberedTable.footer)
            """)
    }

    @Test
    func emptyList() {
        #expect(RememberedTable.render([], isProduction: { _ in false }).hasPrefix("No saved passwords."))
    }

    @Test
    func matchesAliasOrLogin() {
        let entry = record("web", host: "web.example.com", used: nil)
        #expect(RememberedTable.matches(entry, "WEB"))
        #expect(RememberedTable.matches(entry, "jane@web.example.com"))
        #expect(RememberedTable.matches(entry, "web.example.com"))
        #expect(!RememberedTable.matches(entry, "db"))
    }
}

/// The real Secure Enclave, as far as it goes without a finger: sealing needs no Touch ID,
/// opening without an approval must fail.
struct SecureEnclaveSealerTests {
    @Test(.enabled(if: SecureEnclaveSealer.isAvailable))
    func sealsAndRefusesToOpenWithoutTouchID() throws {
        let sealer = SecureEnclaveSealer()
        let sealed = try sealer.seal(Array("hunter2".utf8), boundTo: "jane@web:22")
        #expect(!sealed.box.isEmpty)
        #expect(!String(decoding: sealed.box, as: UTF8.self).contains("hunter2"))
        #expect(throws: RememberError.unusable) {
            try sealer.open(sealed, boundTo: "jane@web:22", approval: nil)
        }
    }
}
