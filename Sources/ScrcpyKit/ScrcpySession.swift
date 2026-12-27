import Foundation

public enum ScrcpyServer {
    /// Phải trùng với file trong Vendor/ (xem scripts/setup.sh): server từ chối phiên bản khác.
    public static let version = "5.2"
}

public struct SessionOptions: Sendable {
    public var maxSize = 1920
    public var bitRate = 8_000_000
    public var maxFPS = 60
    /// nil: phản chiếu màn hình chính. Có giá trị: mở app này trên một màn hình ảo riêng.
    public var virtualDisplayApp: String?
    public var virtualDisplaySize = "1080x1920/420"
    public init() {}

    var serverArguments: [String] {
        var args = ["log_level=info", "tunnel_forward=true", "audio=false", "video_codec=h264",
                    "max_size=\(maxSize)", "video_bit_rate=\(bitRate)", "max_fps=\(maxFPS)"]
        if virtualDisplayApp != nil { args.append("new_display=\(virtualDisplaySize)") }
        return args
    }
}

public enum SessionEvent: Sendable {
    case connected(deviceName: String)
    case video(VideoPacket)
    case clipboard(String)
    case log(String)
    /// error == nil: người dùng chủ động đóng.
    case ended(Error?)
}

/// Một kết nối tới một thiết bị. `onEvent` được gọi từ thread nền; `.ended` đến đúng một lần.
public final class ScrcpySession: @unchecked Sendable {
    public let serial: String
    private let adb: ADB
    private let serverFile: URL
    private let options: SessionOptions
    private let onEvent: @Sendable (SessionEvent) -> Void

    private let lock = NSLock()
    private var stopped = false
    private var ended = false
    private var process: Process?
    private var videoSocket: Socket?
    private var controlSocket: Socket?
    private let writeQueue = DispatchQueue(label: "scrcpy.control.write")

    public init(adb: ADB, serverFile: URL, serial: String, options: SessionOptions = SessionOptions(),
                onEvent: @escaping @Sendable (SessionEvent) -> Void) {
        self.adb = adb
        self.serverFile = serverFile
        self.serial = serial
        self.options = options
        self.onEvent = onEvent
    }

    public func start() {
        Thread.detachNewThread { [self] in
            do {
                try connectAndStream()
            } catch {
                finish(error)
            }
        }
    }

    public func send(_ message: ControlMessage) {
        guard let socket = lock.withLock({ controlSocket }) else { return }
        writeQueue.async { try? socket.write(message.serialized()) }
    }

    public func stop() { finish(nil) }

    // MARK: - Kết nối

    private func connectAndStream() throws {
        let scid = String(format: "%08x", UInt32.random(in: 0...0x7FFF_FFFF))
        let remotePath = "/data/local/tmp/droidmirror-\(scid).jar"
        try adb.run(["push", serverFile.path, remotePath], serial: serial)

        // tcp:0 để adb tự chọn cổng trống và in ra stdout.
        let output = String(decoding: try adb.run(["forward", "tcp:0", "localabstract:scrcpy_\(scid)"], serial: serial),
                            as: UTF8.self)
        guard let port = UInt16(output.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            throw ScrcpyError.adbFailed(command: "forward", output: output)
        }
        defer { _ = try? adb.run(["forward", "--remove", "tcp:\(port)"], serial: serial) }

        try launchServer(scid: scid, remotePath: remotePath)

        // Thứ tự socket cố định: video trước, control sau (audio đang tắt).
        let video = try connectFirstSocket(port: port)
        let control = try Socket(localPort: port)
        let keepGoing: Bool = lock.withLock {
            guard !stopped else { return false }
            videoSocket = video
            controlSocket = control
            return true
        }
        guard keepGoing else { return }

        let nameField = try video.read(exactly: 64)
        let codec = try video.read(exactly: 4).readBE(UInt32.self, at: 0)
        guard codec == 0x6832_3634 else { // "h264"
            throw ScrcpyError.protocolError("unexpected codec: \(String(codec, radix: 16))")
        }
        onEvent(.connected(deviceName: String(decoding: nameField.prefix { $0 != 0 }, as: UTF8.self)))

        Thread.detachNewThread { [self] in readDeviceMessages(control) }
        if let app = options.virtualDisplayApp { send(.startApp(app)) }

        while true {
            onEvent(.video(try VideoPacketReader.next(video.read(exactly:))))
        }
    }

    private func launchServer(scid: String, remotePath: String) throws {
        let p = Process()
        p.executableURL = adb.url
        p.arguments = ["-s", serial, "shell", "CLASSPATH=\(remotePath)", "app_process", "/",
                       "com.genymobile.scrcpy.Server", ScrcpyServer.version, "scid=\(scid)"] + options.serverArguments
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        p.standardInput = FileHandle.nullDevice
        let emit = onEvent
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
            } else {
                emit(.log(String(decoding: data, as: UTF8.self)))
            }
        }
        try p.run()
        let alreadyStopped: Bool = lock.withLock {
            process = p
            return stopped
        }
        if alreadyStopped { p.terminate() }
    }

    /// Với `adb forward`, connect() luôn thành công dù server chưa chạy; phải đọc được byte giả mới chắc.
    private func connectFirstSocket(port: UInt16) throws -> Socket {
        for _ in 0..<100 {
            let (isStopped, running) = lock.withLock { (stopped, process?.isRunning ?? false) }
            if isStopped { throw ScrcpyError.connection("canceled") }
            guard running else { throw ScrcpyError.connection("the server on the phone exited, see the log") }
            if let socket = try? Socket(localPort: port), (try? socket.read(exactly: 1)) != nil {
                return socket
            }
            Thread.sleep(forTimeInterval: 0.1)
        }
        throw ScrcpyError.connection("timed out waiting for the server on the phone")
    }

    // MARK: - Thông điệp điện thoại -> máy tính

    private func readDeviceMessages(_ socket: Socket) {
        do {
            while true {
                switch try socket.read(exactly: 1)[0] {
                case 0: // clipboard
                    let count = Int(try socket.read(exactly: 4).readBE(UInt32.self, at: 0))
                    guard count <= 1 << 18 else { throw ScrcpyError.protocolError("clipboard is too large") }
                    onEvent(.clipboard(String(decoding: try socket.read(exactly: count), as: UTF8.self)))
                case 1: // ACK clipboard
                    _ = try socket.read(exactly: 8)
                case 2: // UHID output
                    let header = try socket.read(exactly: 4)
                    _ = try socket.read(exactly: Int(header.readBE(UInt16.self, at: 2)))
                case let type:
                    throw ScrcpyError.protocolError("unknown message: \(type)")
                }
            }
        } catch {
            finish(error)
        }
    }

    // MARK: - Kết thúc

    private func finish(_ error: Error?) {
        let first: Bool = lock.withLock {
            defer { ended = true; stopped = true }
            return !ended
        }
        guard first else { return }
        let (p, video, control) = lock.withLock { (process, videoSocket, controlSocket) }
        video?.shutdownBoth()
        control?.shutdownBoth()
        // Cho server 1 giây tự dọn dẹp (khôi phục màn hình, xóa file jar) rồi mới ngắt adb shell.
        DispatchQueue.global().asyncAfter(deadline: .now() + 1) {
            if let p, p.isRunning { p.terminate() }
        }
        onEvent(.ended(error))
    }
}
