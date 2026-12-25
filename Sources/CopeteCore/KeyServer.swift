import CryptoKit
import Foundation
import Security

/// The open app gives the history key to the command line tool, so that Touch ID is needed only once.
/// One byte in (`Question`), one byte out (`Status`), followed by the key if there is one.
public enum KeyChannel {
    enum Question: UInt8 { case keyWithoutAsking, key, lock }
    enum Status: UInt8 { case key, locked, untrusted }

    public enum Reply: Equatable, Sendable {
        case key(HistoryKey)
        /// The app is open, but the user has not unlocked the history.
        case locked
        /// The app is closed, or it does not trust this program.
        case unavailable
    }

    public static func request(at path: String, mayAsk: Bool) -> Reply {
        guard let handle = connect(to: path) else { return .unavailable }
        defer { close(handle) }
        // Without a question the answer is immediate. With one, it takes as long as the user does.
        if !mayAsk { setTimeout(handle, seconds: 1) }
        guard write(handle, [(mayAsk ? Question.key : .keyWithoutAsking).rawValue], 1) == 1, let status = read(1, from: handle)?.first else { return .unavailable }
        switch Status(rawValue: status) {
        case .key: return read(32, from: handle).flatMap(HistoryKey.init(data:)).map(Reply.key) ?? .unavailable
        case .locked: return .locked
        case .untrusted, nil: return .unavailable
        }
    }

    /// Makes the app forget the key, and returns once it has. If the app is closed there is nothing to forget.
    /// false if the app is open but does not answer.
    public static func lock(at path: String) -> Bool {
        guard let handle = connect(to: path) else { return true }
        defer { close(handle) }
        setTimeout(handle, seconds: 5)
        return write(handle, [Question.lock.rawValue], 1) == 1 && read(1, from: handle)?.first == Status.locked.rawValue
    }

    // MARK: - Sockets

    static func address(_ path: String) -> sockaddr_un? {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else { return nil }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
        return address
    }

    static func withAddress(_ path: String, _ use: (UnsafePointer<sockaddr>, socklen_t) -> Int32) -> Bool {
        guard var address = address(path) else { return false }
        return withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { use($0, socklen_t(MemoryLayout<sockaddr_un>.size)) == 0 }
        }
    }

    static func newSocket() -> Int32? {
        let handle = socket(AF_UNIX, SOCK_STREAM, 0)
        guard handle >= 0 else { return nil }
        prepare(handle)
        return handle
    }

    static func prepare(_ handle: Int32) {
        var on: Int32 = 1 // The other side may leave: that must be an error, not a signal that ends the program.
        setsockopt(handle, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        _ = fcntl(handle, F_SETFD, FD_CLOEXEC)
    }

    static func setTimeout(_ handle: Int32, seconds: Int) {
        var time = timeval(tv_sec: seconds, tv_usec: 0)
        setsockopt(handle, SOL_SOCKET, SO_RCVTIMEO, &time, socklen_t(MemoryLayout<timeval>.size))
    }

    private static func connect(to path: String) -> Int32? {
        guard let handle = newSocket() else { return nil }
        if withAddress(path, { Darwin.connect(handle, $0, $1) }) { return handle }
        close(handle)
        return nil
    }

    static func read(_ count: Int, from handle: Int32) -> Data? {
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: count)
        while data.count < count {
            let received = Darwin.read(handle, &buffer, count - data.count)
            if received < 0, errno == EINTR { continue }
            guard received > 0 else { return nil }
            data.append(contentsOf: buffer.prefix(received))
        }
        return data
    }
}

public final class KeyServer: @unchecked Sendable {
    /// Returns the key, or nil if the history stays locked. `mayAsk` tells whether to show Touch ID.
    public typealias Provider = @MainActor (_ mayAsk: Bool) async -> HistoryKey?

    private let path: String
    private let trusts: @Sendable (Int32) -> Bool
    private let provider: Provider
    private let lock: @MainActor () -> Void
    private let source: DispatchSourceRead

    /// nil if the socket cannot be created. The tool then asks the user by itself.
    public init?(path: String, trusts: @escaping @Sendable (Int32) -> Bool = Peer.isTool,
                 lock: @escaping @MainActor () -> Void = {}, provider: @escaping Provider) {
        guard let handle = KeyChannel.newSocket() else { return nil }
        unlink(path) // Left by a previous run.
        guard KeyChannel.withAddress(path, { bind(handle, $0, $1) }), chmod(path, 0o600) == 0, listen(handle, 8) == 0 else {
            close(handle)
            return nil
        }
        self.path = path
        self.trusts = trusts
        self.provider = provider
        self.lock = lock
        source = DispatchSource.makeReadSource(fileDescriptor: handle, queue: DispatchQueue(label: "es.0xf1.copete.key"))
        source.setCancelHandler { close(handle) }
        source.setEventHandler { [weak self] in
            let client = accept(handle, nil, nil)
            if client >= 0 { self?.answer(client) }
        }
        source.resume()
    }

    public func stop() {
        source.cancel()
        unlink(path)
    }

    private func answer(_ client: Int32) {
        KeyChannel.prepare(client)
        KeyChannel.setTimeout(client, seconds: 1)
        guard let question = KeyChannel.read(1, from: client)?.first.flatMap(KeyChannel.Question.init) else { close(client); return }
        if question == .lock { // Harmless, so anybody can ask for it.
            Task { @MainActor [lock] in
                lock()
                Self.reply(.locked, to: client)
            }
            return
        }
        guard trusts(client) else { return Self.reply(.untrusted, to: client) }
        Task { @MainActor [provider] in
            let key = await provider(question == .key)
            Self.reply(key == nil ? .locked : .key, key?.data ?? Data(), to: client)
        }
    }

    private static func reply(_ status: KeyChannel.Status, _ data: Data = Data(), to client: Int32) {
        let bytes = [status.rawValue] + data
        _ = write(client, bytes, bytes.count)
        close(client)
    }
}

/// Who is at the other end of a socket.
public enum Peer {
    static let toolIdentifier = "es.0xf1.copete.cli"

    /// Whether it is the copete command, signed with the same certificate as this app.
    /// Never true with ad hoc signatures, which anybody can make.
    @Sendable public static func isTool(_ socket: Int32) -> Bool {
        var token = audit_token_t()
        var size = socklen_t(MemoryLayout<audit_token_t>.size)
        guard getsockopt(socket, SOL_LOCAL, LOCAL_PEERTOKEN, &token, &size) == 0, let certificate = ownCertificate() else { return false }
        let attributes = [kSecGuestAttributeAudit: withUnsafeBytes(of: token) { Data($0) }] as CFDictionary
        let hash = Insecure.SHA1.hash(data: certificate).map { String(format: "%02x", $0) }.joined()
        var code: SecCode?
        var requirement: SecRequirement?
        guard SecCodeCopyGuestWithAttributes(nil, attributes, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString("identifier \"\(toolIdentifier)\" and certificate leaf = H\"\(hash)\"" as CFString,
                                             [], &requirement) == errSecSuccess, let requirement
        else { return false }
        return SecCodeCheckValidity(code, [], requirement) == errSecSuccess
    }

    private static func ownCertificate() -> Data? {
        var code: SecCode?
        var file: SecStaticCode?
        var information: CFDictionary?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
              SecCodeCopyStaticCode(code, [], &file) == errSecSuccess, let file,
              SecCodeCopySigningInformation(file, SecCSFlags(rawValue: kSecCSSigningInformation), &information) == errSecSuccess,
              let certificates = (information as? [CFString: Any])?[kSecCodeInfoCertificates] as? [SecCertificate],
              let leaf = certificates.first else { return nil }
        return SecCertificateCopyData(leaf) as Data
    }
}
