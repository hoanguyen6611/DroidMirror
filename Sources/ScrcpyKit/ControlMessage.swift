import Foundation

public struct VideoSize: Equatable, Sendable {
    public var width: Int
    public var height: Int
    public init(width: Int, height: Int) { self.width = width; self.height = height }
}

public enum InputAction: UInt8, Sendable { case down = 0, up = 1, move = 2 }

/// Thông điệp máy tính -> điện thoại (scrcpy 5.2). Số nguyên theo big-endian.
public enum ControlMessage: Equatable, Sendable {
    case keycode(action: InputAction, keycode: Int32, repeatCount: Int32 = 0, metaState: Int32 = 0)
    case text(String)
    case touch(action: InputAction, x: Int, y: Int, screen: VideoSize)
    case scroll(x: Int, y: Int, screen: VideoSize, horizontal: Float, vertical: Float)
    case backOrScreenOn(InputAction)
    case setClipboard(text: String, paste: Bool)
    case setDisplayPower(Bool)
    case rotateDevice
    case startApp(String)
    case resetVideo

    public static let maxTextBytes = 300
    public static let maxClipboardBytes = (1 << 18) - 14

    public func serialized() -> Data {
        var d = Data()
        switch self {
        case let .keycode(action, keycode, repeatCount, metaState):
            d.append(0)
            d.append(action.rawValue)
            d.appendBE(keycode)
            d.appendBE(repeatCount)
            d.appendBE(metaState)
        case let .text(text):
            let bytes = text.utf8Prefix(Self.maxTextBytes)
            d.append(1)
            d.appendBE(UInt32(bytes.count))
            d.append(bytes)
        case let .touch(action, x, y, screen):
            d.append(2)
            d.append(action.rawValue)
            d.appendBE(Int64(-1)) // POINTER_ID_MOUSE; nút trái được server xử lý như ngón tay
            d.appendPosition(x, y, screen)
            d.appendBE(action == .up ? UInt16(0) : UInt16.max) // lực nhấn
            d.appendBE(action == .move ? Int32(0) : Int32(1)) // nút vừa đổi trạng thái
            d.appendBE(action == .up ? Int32(0) : Int32(1)) // các nút đang giữ
        case let .scroll(x, y, screen, horizontal, vertical):
            d.append(3)
            d.appendPosition(x, y, screen)
            d.appendBE(Self.scrollFixedPoint(horizontal))
            d.appendBE(Self.scrollFixedPoint(vertical))
            d.appendBE(Int32(0))
        case let .backOrScreenOn(action):
            d.append(4)
            d.append(action.rawValue)
        case let .setClipboard(text, paste):
            let bytes = text.utf8Prefix(Self.maxClipboardBytes)
            d.append(9)
            d.appendBE(UInt64(0)) // sequence 0: không cần ACK
            d.append(paste ? 1 : 0)
            d.appendBE(UInt32(bytes.count))
            d.append(bytes)
        case let .setDisplayPower(on):
            d.append(10)
            d.append(on ? 1 : 0)
        case .rotateDevice:
            d.append(11)
        case let .startApp(name):
            let bytes = name.utf8Prefix(255)
            d.append(16)
            d.append(UInt8(bytes.count))
            d.append(bytes)
        case .resetVideo:
            d.append(17)
        }
        return d
    }

    /// [-16, 16] -> Int16
    static func scrollFixedPoint(_ value: Float) -> Int16 {
        guard value.isFinite else { return 0 }
        let normalized = max(-1, min(1, value / 16))
        return Int16(min(Float(Int16.max), normalized * 32768))
    }
}

extension Data {
    mutating func appendBE<T: FixedWidthInteger>(_ value: T) {
        Swift.withUnsafeBytes(of: value.bigEndian) { append(contentsOf: $0) }
    }

    mutating func appendPosition(_ x: Int, _ y: Int, _ screen: VideoSize) {
        appendBE(Int32(clamping: x))
        appendBE(Int32(clamping: y))
        appendBE(UInt16(clamping: screen.width))
        appendBE(UInt16(clamping: screen.height))
    }

    func readBE<T: FixedWidthInteger>(_ type: T.Type, at offset: Int) -> T {
        var value: T = 0
        for i in 0..<MemoryLayout<T>.size {
            value = (value << 8) | T(truncatingIfNeeded: self[startIndex + offset + i])
        }
        return value
    }
}

extension String {
    /// Cắt theo số byte UTF-8 mà không cắt giữa ký tự.
    func utf8Prefix(_ limit: Int) -> Data {
        if utf8.count <= limit { return Data(utf8) }
        var out = Data()
        for ch in self {
            let bytes = Array(String(ch).utf8)
            if out.count + bytes.count > limit { break }
            out.append(contentsOf: bytes)
        }
        return out
    }
}
