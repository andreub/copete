import CryptoKit
import Foundation

/// The key that encrypts the history. It only exists in memory: on disk there is a `Vault`.
public struct HistoryKey: Equatable, Sendable {
    let key: SymmetricKey

    public init() { key = SymmetricKey(size: .bits256) }
    public init?(data: Data) {
        guard data.count == 32 else { return nil }
        key = SymmetricKey(data: data)
    }
    public var data: Data { key.withUnsafeBytes { Data($0) } }

    /// `column` ties the data to its place, so that a name cannot be passed off as a text.
    func seal(_ data: Data, column: String) throws -> Data {
        guard let sealed = try AES.GCM.seal(data, using: derived("content"), authenticating: Data(column.utf8)).combined
        else { throw StoreError(description: "AES-GCM") }
        return sealed
    }

    func open(_ sealed: Data, column: String) throws -> Data {
        try AES.GCM.open(AES.GCM.SealedBox(combined: sealed), using: derived("content"), authenticating: Data(column.utf8))
    }

    /// Finds repeated clips without storing what they say, not even as a hash that could be guessed.
    func digest(_ text: String) -> String {
        HMAC<SHA256>.authenticationCode(for: Data(text.utf8), using: derived("digest"))
            .map { String(format: "%02x", $0) }.joined()
    }

    /// Opens the clips saved while the history was locked.
    var inboxKey: Curve25519.KeyAgreement.PrivateKey {
        get throws { try .init(rawRepresentation: derived("inbox").withUnsafeBytes { Data($0) }) }
    }

    private func derived(_ use: String) -> SymmetricKey {
        HKDF<SHA256>.deriveKey(inputKeyMaterial: key, info: Data("es.0xf1.copete.\(use)".utf8), outputByteCount: 32)
    }
}

/// HPKE, with the encapsulated key in front of the message.
enum SealedMessage {
    static func seal<K: HPKEDiffieHellmanPublicKey>(_ data: Data, to key: K, suite: HPKE.Ciphersuite, info: String) throws -> Data {
        var sender = try HPKE.Sender(recipientKey: key, ciphersuite: suite, info: Data(info.utf8))
        let message = try sender.seal(data)
        return sender.encapsulatedKey + message
    }

    static func open<K: HPKEDiffieHellmanPrivateKey>(_ data: Data, with key: K, suite: HPKE.Ciphersuite, info: String,
                                                     encapsulatedBytes: Int) throws -> Data {
        guard data.count > encapsulatedBytes else { throw StoreError(description: "HPKE") }
        var recipient = try HPKE.Recipient(privateKey: key, ciphersuite: suite, info: Data(info.utf8),
                                           encapsulatedKey: Data(data.prefix(encapsulatedBytes)))
        return try recipient.open(Data(data.dropFirst(encapsulatedBytes)))
    }
}
