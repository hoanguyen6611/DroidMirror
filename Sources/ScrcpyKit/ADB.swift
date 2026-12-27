import Foundation

public enum ScrcpyError: LocalizedError {
    case adbNotFound
    case serverNotFound
    case adbFailed(command: String, output: String)
    case connection(String)
    case protocolError(String)

    public var errorDescription: String? {
        switch self {
        case .adbNotFound: return "adb not found. Install it with: brew install android-platform-tools"
        case .serverNotFound: return "scrcpy-server is missing. Run scripts/setup.sh first."
        case let .adbFailed(command, output): return "adb \(command) failed: \(output)"
        case let .connection(message): return "Connection error: \(message)"
        case let .protocolError(message): return "Protocol error: \(message)"
        }
    }
}

public struct AndroidDevice: Identifiable, Hashable, Sendable {
    public let serial: String
    public let state: String
    public let model: String
    public var id: String { serial }
    public var isReady: Bool { state == "device" }
}

public struct ADB: Sendable {
    public let url: URL
    public init(url: URL) { self.url = url }

    public static func locate() throws -> ADB {
        let env = ProcessInfo.processInfo.environment
        var candidates: [String] = []
        if let custom = env["ADB"] { candidates.append(custom) }
        candidates += (env["PATH"] ?? "").split(separator: ":").map { "\($0)/adb" }
        candidates += [
            NSHomeDirectory() + "/Library/Android/sdk/platform-tools/adb",
            "/opt/homebrew/bin/adb",
            "/usr/local/bin/adb",
        ]
        guard let path = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            throw ScrcpyError.adbNotFound
        }
        return ADB(url: URL(fileURLWithPath: path))
    }

    /// Chạy và đợi xong. Đừng gọi trên main thread.
    @discardableResult
    public func run(_ args: [String], serial: String? = nil) throws -> Data {
        let process = Process()
        process.executableURL = url
        process.arguments = (serial.map { ["-s", $0] } ?? []) + args
        let out = Pipe(), err = Pipe()
        process.standardOutput = out
        process.standardError = err
        process.standardInput = FileHandle.nullDevice
        try process.run()

        // Đọc song song hai pipe để không bị kẹt khi một bên đầy.
        final class Box: @unchecked Sendable { var data = Data() }
        let errorBox = Box()
        let group = DispatchGroup()
        DispatchQueue.global().async(group: group) {
            errorBox.data = err.fileHandleForReading.readDataToEndOfFile()
        }
        let output = out.fileHandleForReading.readDataToEndOfFile()
        group.wait()
        process.waitUntilExit()

        guard process.terminationStatus == 0 else {
            let text = String(decoding: errorBox.data + output, as: UTF8.self)
            throw ScrcpyError.adbFailed(command: args.first ?? "",
                                        output: text.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return output
    }

    public func devices() throws -> [AndroidDevice] {
        Self.parseDevices(String(decoding: try run(["devices", "-l"]), as: UTF8.self))
    }

    static func parseDevices(_ output: String) -> [AndroidDevice] {
        output.split(whereSeparator: \.isNewline).compactMap { line in
            if line.hasPrefix("List of devices") || line.hasPrefix("*") { return nil }
            let fields = line.split(whereSeparator: \.isWhitespace).map(String.init)
            guard fields.count >= 2 else { return nil }
            let model = fields.first { $0.hasPrefix("model:") }?.dropFirst(6)
            return AndroidDevice(serial: fields[0], state: fields[1],
                                 model: model.map { $0.replacingOccurrences(of: "_", with: " ") } ?? fields[0])
        }
    }

    public func screenshotPNG(serial: String) throws -> Data {
        try run(["exec-out", "screencap", "-p"], serial: serial)
    }

    public func install(apk: URL, serial: String) throws {
        try run(["install", "-r", apk.path], serial: serial)
    }
}
