import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// Socket TCP chặn (blocking) tới localhost.
final class Socket: @unchecked Sendable {
    private let fd: Int32

    init(localPort: UInt16) throws {
        #if canImport(Darwin)
        fd = socket(AF_INET, SOCK_STREAM, 0)
        #else
        fd = socket(AF_INET, Int32(SOCK_STREAM.rawValue), 0)
        #endif
        guard fd >= 0 else { throw ScrcpyError.connection("could not create a socket") }

        var one: Int32 = 1
        let len = socklen_t(MemoryLayout<Int32>.size)
        setsockopt(fd, Int32(IPPROTO_TCP), TCP_NODELAY, &one, len)
        #if canImport(Darwin)
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, len)
        #endif

        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = localPort.bigEndian
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")
        let handle = fd
        let rc = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(handle, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        if rc != 0 {
            // deinit vẫn chạy vì mọi thuộc tính đã được khởi tạo, nên không close ở đây.
            throw ScrcpyError.connection("could not connect to port \(localPort)")
        }
    }

    deinit { _ = close(fd) }

    func read(exactly count: Int) throws -> Data {
        guard count > 0 else { return Data() }
        var data = Data(count: count)
        var offset = 0
        while offset < count {
            let n = data.withUnsafeMutableBytes { recv(fd, $0.baseAddress! + offset, count - offset, 0) }
            if n > 0 {
                offset += n
            } else if n < 0 && errno == EINTR {
                continue
            } else {
                throw ScrcpyError.connection("the device disconnected")
            }
        }
        return data
    }

    func write(_ data: Data) throws {
        #if canImport(Darwin)
        let flags: Int32 = 0
        #else
        let flags = Int32(MSG_NOSIGNAL.rawValue)
        #endif
        var offset = 0
        while offset < data.count {
            let n = data.withUnsafeBytes { send(fd, $0.baseAddress! + offset, data.count - offset, flags) }
            if n > 0 {
                offset += n
            } else if n < 0 && errno == EINTR {
                continue
            } else {
                throw ScrcpyError.connection("could not send data to the device")
            }
        }
    }

    /// Làm các lệnh read đang chờ thoát ra ngay.
    func shutdownBoth() { _ = shutdown(fd, Int32(SHUT_RDWR)) }
}
