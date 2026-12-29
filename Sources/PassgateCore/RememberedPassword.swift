//
//  Passgate
//
//  Created by Marc Märdian on 29.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

import Foundation

/// Which server a remembered password belongs to: user, host name and port as the Mac's ssh
/// resolves them. Never a name the server sent.
public struct RememberKey: Hashable, Sendable, Codable {
    public let user: String
    public let hostname: String
    public let port: Int

    public init(user: String, hostname: String, port: Int) {
        self.user = user
        self.hostname = hostname.lowercased()
        self.port = port
    }

    /// Only for a host whose ssh login is known; without a user there is nothing to key on.
    public init?(_ host: SSHHost) {
        guard let user = host.user, !user.isEmpty, !host.hostname.isEmpty else { return nil }
        self.init(user: user, hostname: host.hostname, port: host.port ?? 22)
    }

    /// `jane@web.example.com:22`, also what the encryption is bound to.
    public var canonical: String { "\(user)@\(hostname):\(port)" }
}

/// A password sealed so that only this Mac's Secure Enclave, after Touch ID, can open it.
public struct SealedSecret: Equatable, Sendable, Codable {
    /// The Secure Enclave key, wrapped by the Secure Enclave itself; useless on another Mac.
    public let keyBlob: Data
    /// The public half of the one-time key the password was sealed with.
    public let ephemeralKey: Data
    /// AES-GCM nonce, ciphertext and tag.
    public let box: Data

    public init(keyBlob: Data, ephemeralKey: Data, box: Data) {
        self.keyBlob = keyBlob
        self.ephemeralKey = ephemeralKey
        self.box = box
    }
}

/// One remembered password, as stored in `~/.passgate/remembered/`.
public struct RememberedPassword: Equatable, Sendable, Codable {
    public static let formatVersion = 1

    public var version = RememberedPassword.formatVersion
    public let key: RememberKey
    /// The alias the user types after `ssh`, for `passgate remembered` and `forget`.
    public let alias: String
    public let savedAt: Date
    public var lastUsedAt: Date?
    /// false until sudo accepted the password: only then it is offered with Touch ID.
    public var confirmed: Bool
    /// When the password (typed or saved) last went to the server. A retry from sudo shortly
    /// after means the server rejected it.
    public var lastHandedAt: Date?
    /// Whether that last hand-over was the saved password (true) or a freshly typed one.
    public var lastHandedWasSaved: Bool
    public let sealed: SealedSecret

    public init(key: RememberKey, alias: String, savedAt: Date, sealed: SealedSecret) {
        self.key = key
        self.alias = alias
        self.savedAt = savedAt
        self.lastUsedAt = nil
        self.confirmed = false
        self.lastHandedAt = savedAt
        self.lastHandedWasSaved = false
        self.sealed = sealed
    }
}

/// Seals and opens passwords. The real one uses the Secure Enclave; tests use a fake.
public protocol SecretSealer: Sendable {
    /// No Touch ID needed: sealing only uses the public half of a new Secure Enclave key.
    func seal(_ secret: [UInt8], boundTo label: String) throws -> SealedSecret
    /// Needs an approval from `TouchIDGate` (the real sealer) to open.
    func open(_ sealed: SealedSecret, boundTo label: String, approval: TouchIDApproval?) throws -> [UInt8]
}

/// Proof that the user just passed Touch ID, handed from the panel to the sealer.
/// Wraps the authenticated `LAContext`; opaque to everyone else.
public final class TouchIDApproval: @unchecked Sendable {
    let context: AnyObject?

    init(context: AnyObject?) {
        self.context = context
    }

    /// For fakes in tests.
    public static func forTesting() -> TouchIDApproval { TouchIDApproval(context: nil) }
}

/// What the agent does for a request, decided before the panel opens.
public struct RememberPlan: Equatable, Sendable {
    public enum Ask: Equatable, Sendable {
        /// A confirmed password is saved: Touch ID instead of the field.
        case touchID
        /// The normal field, maybe with the "remember" checkbox.
        case password
    }

    public enum Notice: Equatable, Sendable {
        case wrongPassword
        /// The saved password was sent and sudo asked again: it is wrong and was deleted.
        case savedRejected
    }

    public enum Change: Equatable, Sendable {
        case none
        case delete
        case confirm
    }

    public let ask: Ask
    public let notice: Notice?
    /// The checkbox: nil hides it; otherwise its label and whether it starts ticked.
    public let offer: Offer?
    /// What happens to the stored record before the panel opens.
    public let change: Change

    public struct Offer: Equatable, Sendable {
        public let label: String
        public let startsChecked: Bool
    }

    /// sudo asks again within seconds after a wrong password; later requests are new ones.
    public static let retryWindow: TimeInterval = 60

    /// - Parameters:
    ///   - record: What is stored for this server, if anything.
    ///   - attempt: The attempt number the server sent (2 and up after a wrong password).
    ///   - canRemember: false for unverified senders, hosts without a known login, or a Mac
    ///     without a Secure Enclave.
    public static func make(
        record: RememberedPassword?,
        attempt: Int,
        isProduction: Bool,
        canRemember: Bool,
        hostTitle: String,
        now: Date
    ) -> RememberPlan {
        let retry = attempt > 1
        let freshOffer = canRemember
            ? Offer(label: "Remember for \(hostTitle) on this Mac · Touch ID", startsChecked: !isProduction)
            : nil

        guard let record else {
            return RememberPlan(ask: .password, notice: retry ? .wrongPassword : nil, offer: freshOffer, change: .none)
        }

        let justHanded = record.lastHandedAt.map { now.timeIntervalSince($0) >= 0 && now.timeIntervalSince($0) <= retryWindow } ?? false
        if retry && justHanded {
            if record.lastHandedWasSaved {
                let offer = canRemember
                    ? Offer(label: "Remember the new password · Touch ID", startsChecked: !isProduction)
                    : nil
                return RememberPlan(ask: .password, notice: .savedRejected, offer: offer, change: .delete)
            }
            // A freshly typed password that was wrong: never kept.
            return RememberPlan(ask: .password, notice: .wrongPassword, offer: freshOffer, change: .delete)
        }

        guard canRemember else {
            return RememberPlan(ask: .password, notice: retry ? .wrongPassword : nil, offer: nil, change: .none)
        }
        // Not rejected right away: sudo took it.
        return RememberPlan(ask: .touchID, notice: retry ? .wrongPassword : nil, offer: nil, change: record.confirmed ? .none : .confirm)
    }
}

/// The folder of remembered passwords. Each file holds one sealed password and when it was
/// used, **never the password in the clear**; folder 0700, files 0600.
public struct RememberStore: Sendable {
    public let directory: URL
    let sealer: any SecretSealer

    /// `<home>/.passgate/remembered`.
    public static func defaultDirectory(environment: [String: String]) -> URL {
        SetupFiles.home(environment: environment).appending(path: ".passgate/remembered")
    }

    public init(directory: URL, sealer: any SecretSealer) {
        self.directory = directory
        self.sealer = sealer
    }

    public func record(for key: RememberKey) -> RememberedPassword? {
        guard let data = try? Data(contentsOf: file(for: key)),
              let record = try? Self.decoder.decode(RememberedPassword.self, from: data),
              record.version == RememberedPassword.formatVersion, record.key == key
        else { return nil }
        return record
    }

    public func all() -> [RememberedPassword] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false))) ?? []
        return names.filter { $0.hasSuffix(".json") }.compactMap { name in
            (try? Data(contentsOf: directory.appending(path: name))).flatMap { try? Self.decoder.decode(RememberedPassword.self, from: $0) }
        }
        .sorted { $0.alias.lowercased() < $1.alias.lowercased() }
    }

    /// Seals and stores a typed password, unconfirmed until sudo took it.
    public func save(_ password: [UInt8], for key: RememberKey, alias: String, now: Date) throws {
        let sealed = try sealer.seal(password, boundTo: key.canonical)
        try write(RememberedPassword(key: key, alias: alias, savedAt: now, sealed: sealed))
    }

    /// Opens the saved password with the user's Touch ID approval and notes the hand-over.
    public func open(for key: RememberKey, approval: TouchIDApproval, now: Date) throws -> [UInt8] {
        guard var record = record(for: key) else { throw RememberError.notFound }
        let password = try sealer.open(record.sealed, boundTo: key.canonical, approval: approval)
        record.lastUsedAt = now
        record.lastHandedAt = now
        record.lastHandedWasSaved = true
        try? write(record)
        return password
    }

    public func apply(_ change: RememberPlan.Change, for key: RememberKey) {
        switch change {
        case .none: break
        case .delete: delete(key)
        case .confirm:
            guard var record = record(for: key) else { return }
            record.confirmed = true
            try? write(record)
        }
    }

    public func delete(_ key: RememberKey) {
        try? FileManager.default.removeItem(at: file(for: key))
    }

    func file(for key: RememberKey) -> URL {
        // A file name without the user or host in it: a hash of the canonical key.
        let name = SHA256Hex.of(key.canonical)
        return directory.appending(path: "\(name).json")
    }

    private func write(_ record: RememberedPassword) throws {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let data = try Self.encoder.encode(record)
        let target = file(for: record.key)
        let temporary = directory.appending(path: ".\(UUID().uuidString).tmp")
        guard fileManager.createFile(atPath: temporary.path(percentEncoded: false), contents: data, attributes: [.posixPermissions: 0o600]) else {
            throw RememberError.cannotWrite
        }
        _ = try fileManager.replaceItemAt(target, withItemAt: temporary)
    }

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
}

public enum RememberError: Error, Equatable, CustomStringConvertible {
    case notFound
    case cannotWrite
    case noSecureEnclave
    /// The key no longer opens: fingerprints changed, or the file comes from another Mac.
    case unusable

    public var description: String {
        switch self {
        case .notFound: "no saved password"
        case .cannotWrite: "could not write the saved password"
        case .noSecureEnclave: "this Mac has no Secure Enclave"
        case .unusable: "the saved password can no longer be opened"
        }
    }
}

/// The text of `passgate remembered`.
public enum RememberedTable {
    public static let footer = "Stored on this Mac only, sealed by its Secure Enclave. Touch ID is needed every time."

    public static func render(
        _ records: [RememberedPassword],
        isProduction: (RememberedPassword) -> Bool,
        calendar: Calendar = .current
    ) -> String {
        guard !records.isEmpty else {
            return "No saved passwords. Tick \"Remember\" in the panel to save one."
        }
        let header = ["HOST", "LOGIN", "SAVED", "LAST USED", ""]
        let rows = records.map { record in
            [
                record.alias,
                "\(record.key.user)@\(record.key.hostname)" + (record.key.port == 22 ? "" : ":\(record.key.port)"),
                day(record.savedAt, calendar),
                record.lastUsedAt.map { day($0, calendar) } ?? (record.confirmed ? "never" : "waiting for sudo"),
                isProduction(record) ? "PRD" : "",
            ]
        }
        let widths = header.indices.map { column in ([header] + rows).map { $0[column].count }.max() ?? 0 }
        let lines = ([header] + rows).map { row in
            row.indices.map { $0 == row.count - 1 ? row[$0] : row[$0].padding(toLength: widths[$0] + 2, withPad: " ", startingAt: 0) }
                .joined().trimmingCharacters(in: .whitespaces)
        }
        return (lines + ["", footer]).joined(separator: "\n")
    }

    /// Alias, host name or canonical login, case insensitive.
    public static func matches(_ record: RememberedPassword, _ name: String) -> Bool {
        let name = name.lowercased()
        return [record.alias.lowercased(), record.key.hostname, record.key.canonical.lowercased(), "\(record.key.user)@\(record.key.hostname)".lowercased()]
            .contains(name)
    }

    static func day(_ date: Date, _ calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}
