import CryptoKit
import Foundation
import LocalAuthentication

public enum UnlockError: Error, CustomStringConvertible {
    /// The user said no.
    case cancelled
    /// The user could not be identified now. It can work later.
    case failed(String)
    /// The user was identified, but the key does not open the history: for example, it was made in another Mac.
    case unusable(String)

    public var description: String {
        switch self {
        case .cancelled: tr("the history is still locked", "el historial sigue bloqueado")
        case .failed(let reason): reason
        case .unusable: tr("this Mac cannot decrypt the history", "este Mac no puede descifrar el historial")
        }
    }
}

/// What is stored on disk to get the history key back. The Secure Enclave of this Mac has to open it,
/// and it only does so for the user: Touch ID, Apple Watch or the password of the Mac.
public struct Vault: Equatable, Sendable {
    /// Not the key itself: a reference that only the Secure Enclave that made it understands.
    let enclaveKey: Data
    let wrappedKey: Data
    /// Encrypts clips while the history is locked.
    let inboxPublicKey: Data

    private static let suite = HPKE.Ciphersuite.P256_SHA256_AES_GCM_256

    public static var isAvailable: Bool { SecureEnclave.isAvailable }

    init(enclaveKey: Data, wrappedKey: Data, inboxPublicKey: Data) {
        self.enclaveKey = enclaveKey
        self.wrappedKey = wrappedKey
        self.inboxPublicKey = inboxPublicKey
    }

    /// `requiresUser` is off only in tests, which cannot use Touch ID.
    public init(protecting key: HistoryKey, requiresUser: Bool = true) throws {
        var flags: SecAccessControlCreateFlags = [.privateKeyUsage]
        if requiresUser { flags.insert(.userPresence) }
        var error: Unmanaged<CFError>?
        guard let access = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenUnlockedThisDeviceOnly, flags, &error)
        else { throw error?.takeRetainedValue() ?? StoreError(description: "SecAccessControl") }
        let enclave = try SecureEnclave.P256.KeyAgreement.PrivateKey(accessControl: access)
        enclaveKey = enclave.dataRepresentation
        wrappedKey = try SealedMessage.seal(key.data, to: enclave.publicKey, suite: Self.suite, info: "es.0xf1.copete.vault")
        inboxPublicKey = try key.inboxKey.publicKey.rawRepresentation
    }

    /// Asks the user and waits for the answer: do not call it from the main thread of the app.
    /// macOS shows `reason` after "Copete is trying to".
    /// Without `asking`, it only opens vaults made with `requiresUser` off: the Secure Enclave refuses the rest.
    public func unlock(reason: String, asking: Bool = true) throws -> HistoryKey {
        let context = LAContext()
        guard asking else {
            context.interactionNotAllowed = true
            return try open(with: context)
        }
        guard let access = SecAccessControlCreateWithFlags(
            nil, kSecAttrAccessibleWhenUnlockedThisDeviceOnly, [.privateKeyUsage, .userPresence], nil)
        else { throw UnlockError.failed("SecAccessControl") }

        // Asked apart from using the key, to tell a "no" from a key that does not work.
        let answer = Answer()
        context.evaluateAccessControl(access, operation: .useKeyKeyExchange, localizedReason: reason) { _, error in
            answer.error = error
            answer.ready.signal()
        }
        answer.ready.wait()
        if let error = answer.error {
            let cancelled: [LAError.Code] = [.userCancel, .appCancel, .systemCancel]
            if let code = (error as? LAError)?.code, cancelled.contains(code) { throw UnlockError.cancelled }
            throw UnlockError.failed(error.localizedDescription)
        }
        return try open(with: context)
    }

    func open(with context: LAContext) throws -> HistoryKey {
        do {
            let enclave = try SecureEnclave.P256.KeyAgreement.PrivateKey(dataRepresentation: enclaveKey, authenticationContext: context)
            let data = try SealedMessage.open(wrappedKey, with: enclave, suite: Self.suite, info: "es.0xf1.copete.vault", encapsulatedBytes: 65)
            guard let key = HistoryKey(data: data) else { throw StoreError(description: "key size") }
            return key
        } catch let error as LAError {
            throw UnlockError.failed(error.localizedDescription)
        } catch {
            throw UnlockError.unusable(String(describing: error))
        }
    }

    /// Written once by the reply, before the semaphore lets anybody read it.
    private final class Answer: @unchecked Sendable {
        let ready = DispatchSemaphore(value: 0)
        var error: Error?
    }

    // MARK: - Clips saved while the history is locked

    private static let inboxSuite = HPKE.Ciphersuite.Curve25519_SHA256_ChachaPoly

    func sealForInbox(_ data: Data) throws -> Data {
        try SealedMessage.seal(data, to: Curve25519.KeyAgreement.PublicKey(rawRepresentation: inboxPublicKey),
                               suite: Self.inboxSuite, info: "es.0xf1.copete.inbox")
    }

    static func openFromInbox(_ data: Data, with key: HistoryKey) throws -> Data {
        try SealedMessage.open(data, with: key.inboxKey, suite: inboxSuite, info: "es.0xf1.copete.inbox", encapsulatedBytes: 32)
    }
}
