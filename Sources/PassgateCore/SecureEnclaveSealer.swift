//
//  Passgate
//
//  Created by Marc Märdian on 29.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

import CryptoKit
import Foundation
import LocalAuthentication
import Security

/// Seals each password with its own Secure Enclave key that only works after Touch ID.
///
/// The private key never leaves the Secure Enclave; the file only holds it wrapped by the
/// Secure Enclave, which is useless on any other Mac. The key requires the fingerprints
/// enrolled right now (`biometryCurrentSet`): adding or removing a finger makes every saved
/// password unusable, and Passgate then deletes it. No passcode fallback.
///
/// Sealing: a one-time P-256 key agrees on a secret with the Secure Enclave key's public half,
/// HKDF-SHA256 turns it into an AES-GCM key, and the host's canonical name is authenticated
/// with the ciphertext, so a file renamed to another host does not open.
public struct SecureEnclaveSealer: SecretSealer {
    public init() {}

    /// A Secure Enclave and Touch ID with at least one finger: without both, a key bound to
    /// `biometryCurrentSet` cannot be created (virtual Macs, Macs without Touch ID).
    public static var isAvailable: Bool {
        guard SecureEnclave.isAvailable else { return false }
        var error: NSError?
        return LAContext().canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
    }

    static func accessControl() throws -> SecAccessControl {
        var error: Unmanaged<CFError>?
        guard let control = SecAccessControlCreateWithFlags(
            nil, kSecAttrAccessibleWhenUnlockedThisDeviceOnly, [.privateKeyUsage, .biometryCurrentSet], &error
        ) else {
            throw RememberError.noSecureEnclave
        }
        return control
    }

    public func seal(_ secret: [UInt8], boundTo label: String) throws -> SealedSecret {
        guard Self.isAvailable else { throw RememberError.noSecureEnclave }
        let enclaveKey = try SecureEnclave.P256.KeyAgreement.PrivateKey(accessControl: Self.accessControl())
        let oneTime = P256.KeyAgreement.PrivateKey()
        let shared = try oneTime.sharedSecretFromKeyAgreement(with: enclaveKey.publicKey)
        let key = Self.symmetricKey(shared, ephemeral: oneTime.publicKey.rawRepresentation, label: label)
        let box = try AES.GCM.seal(Data(secret), using: key, authenticating: Data(label.utf8))
        guard let combined = box.combined else { throw RememberError.cannotWrite }
        return SealedSecret(keyBlob: enclaveKey.dataRepresentation, ephemeralKey: oneTime.publicKey.rawRepresentation, box: combined)
    }

    public func open(_ sealed: SealedSecret, boundTo label: String, approval: TouchIDApproval?) throws -> [UInt8] {
        guard let context = approval?.context as? LAContext else { throw RememberError.unusable }
        do {
            let enclaveKey = try SecureEnclave.P256.KeyAgreement.PrivateKey(
                dataRepresentation: sealed.keyBlob, authenticationContext: context
            )
            let oneTime = try P256.KeyAgreement.PublicKey(rawRepresentation: sealed.ephemeralKey)
            let shared = try enclaveKey.sharedSecretFromKeyAgreement(with: oneTime)
            let key = Self.symmetricKey(shared, ephemeral: sealed.ephemeralKey, label: label)
            let plain = try AES.GCM.open(AES.GCM.SealedBox(combined: sealed.box), using: key, authenticating: Data(label.utf8))
            return Array(plain)
        } catch {
            throw RememberError.unusable
        }
    }

    private static func symmetricKey(_ shared: SharedSecret, ephemeral: Data, label: String) -> SymmetricKey {
        shared.hkdfDerivedSymmetricKey(
            using: SHA256.self, salt: ephemeral, sharedInfo: Data("passgate remember v1 \(label)".utf8), outputByteCount: 32
        )
    }
}

/// The system Touch ID dialog, with the host in its text.
@MainActor
public final class TouchIDGate {
    private var context: LAContext?

    public init() {}

    public enum Answer: Sendable {
        case approved(TouchIDApproval)
        case cancelled
        case failed
    }

    /// - Parameter reason: Completes "Passgate is trying to …", for example
    ///   "send the saved password to web". The reply comes on any thread.
    public func ask(reason: String, reply: @escaping @Sendable (Answer) -> Void) {
        let context = LAContext()
        // Every request needs a fresh fingerprint, no grace period.
        context.touchIDAuthenticationAllowableReuseDuration = 0
        context.localizedCancelTitle = "Type password instead"
        self.context = context
        guard let control = try? SecureEnclaveSealer.accessControl() else {
            reply(.failed)
            return
        }
        let approval = TouchIDApproval(context: context)
        context.evaluateAccessControl(control, operation: .useKeyKeyExchange, localizedReason: reason) { ok, error in
            if ok {
                // From here on the context belongs to the approval; `cancel()` must not touch it.
                Task { @MainActor in self.context = nil }
                reply(.approved(approval))
            } else if let error = error as? LAError, [.userCancel, .appCancel, .systemCancel, .userFallback].contains(error.code) {
                reply(.cancelled)
            } else {
                reply(.failed)
            }
        }
    }

    /// Closes the system dialog, for "Type a different password".
    public func cancel() {
        context?.invalidate()
    }
}

/// Hex SHA-256, for file names that do not reveal the host.
enum SHA256Hex {
    static func of(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
