import CommonCore
import Darwin
import Foundation

/// Blocking POSIX unix-domain socket client.
/// Used instead of Network.framework in the CLI because NWConnection has a significant
/// per-process cold-start cost, and the CLI is a short-lived process.
final class PosixUnixSocket {
    private let fd: Int32

    private init(fd: Int32) {
        self.fd = fd
    }

    deinit {
        close(fd)
    }

    enum ConnectError: Error {
        case connectFailed(String)
        case customError(String)
    }

    private static func errnoDescription(_ code: Int32) -> String {
        unsafe String(cString: strerror(code))
    }

    /// Connect to the server socket and perform the protocol version handshake.
    static func connect(path: String) -> Result<PosixUnixSocket, ConnectError> {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else {
            return .failure(.connectFailed("socket() failed: \(Self.errnoDescription(errno))"))
        }
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let pathBytes = Array(path.utf8)
        guard pathBytes.count < 104 else {
            close(fd)
            return .failure(.customError("Socket path is too long"))
        }
        withUnsafeMutableBytes(of: &addr.sun_path) { ptr in
            for (i, b) in pathBytes.enumerated() { unsafe ptr[i] = b }
        }
        let len = socklen_t(MemoryLayout<sockaddr_un>.size)
        let connectResult = withUnsafePointer(to: &addr) { ptr in
            unsafe ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sp in
                unsafe Darwin.connect(fd, sp, len)
            }
        }
        guard connectResult == 0 else {
            let err = errno
            close(fd)
            return .failure(.connectFailed("connect() failed: \(Self.errnoDescription(err))"))
        }
        let socket = PosixUnixSocket(fd: fd)

        // Protocol version handshake, identical byte layout to the Network.framework implementation
        if socket.writeUInt32(SOCKET_PROTOCOL_VERSION).error != nil {
            return .failure(.connectFailed("Failed to write protocol version"))
        }
        switch socket.readUInt32() {
            case .success(let serverVersion) where serverVersion != SOCKET_PROTOCOL_VERSION:
                let msg = """
                    Client SOCKET_PROTOCOL_VERSION: \(SOCKET_PROTOCOL_VERSION)
                    Server SOCKET_PROTOCOL_VERSION: \(serverVersion)

                    The client and server versions are incompatible. (Potential fix: restart AeroSpace)
                    """
                return .failure(.customError(msg))
            case .success:
                return .success(socket)
            case .failure(let err):
                return .failure(.connectFailed(err))
        }
    }

    func writeAtomic(_ msg: Codable) -> ((), error: String?) {
        let payload = Result { try JSONEncoder().encode(msg) }.getOrDie()
        var data = withUnsafeBytes(of: UInt32(payload.count)) { pointer in unsafe Data.init(pointer) }
        check(data.count == 4)
        data.append(payload)
        return writeAll(data).toTuple()
    }

    func readNonAtomic() -> Result<Data, String> {
        switch readUInt32() {
            case .success(let size):
                return read(bytes: Int(size))
            case .failure(let err):
                return .failure(err)
        }
    }

    func writeUInt32(_ int: UInt32) -> ((), error: String?) {
        let data = withUnsafeBytes(of: int) { pointer in unsafe Data.init(pointer) }
        return writeAll(data).toTuple()
    }

    func readUInt32() -> Result<UInt32, String> {
        read(bytes: 4).map { data in
            unsafe data.withUnsafeBytes { pointer in unsafe pointer.load(as: UInt32.self) }
        }
    }

    /// Streaming read for subscribe: read one length-prefixed message. Returns nil on EOF/error.
    func readAtomicMessage() -> Data? {
        guard case .success(let size) = readUInt32() else { return nil }
        guard case .success(let data) = read(bytes: Int(size)) else { return nil }
        return data
    }

    private func writeAll(_ data: Data) -> Result<(), String> {
        let bytes = [UInt8](data)
        return bytes.withUnsafeBufferPointer { ptr in
            var offset = 0
            while offset < ptr.count {
                let n = unsafe Darwin.write(fd, ptr.baseAddress! + offset, ptr.count - offset)
                if n < 0 && errno == EINTR { continue }
                if n <= 0 {
                    return .failure("write() failed: \(Self.errnoDescription(errno))")
                }
                offset += n
            }
            return .success(())
        }
    }

    private func read(bytes size: Int) -> Result<Data, String> {
        var data = Data(capacity: size)
        var buf = [UInt8](repeating: 0, count: max(size, 1))
        while data.count < size {
            let n = unsafe Darwin.read(fd, &buf, size - data.count)
            if n < 0 && errno == EINTR { continue }
            if n <= 0 {
                return .failure("read() failed: \(Self.errnoDescription(errno))")
            }
            data.append(contentsOf: buf[0 ..< n])
        }
        return .success(data)
    }
}

extension Result where Success == (), Failure == String {
    func toTuple() -> ((), error: String?) {
        switch self {
            case .success: ((), nil)
            case .failure(let err): ((), err)
        }
    }
}
