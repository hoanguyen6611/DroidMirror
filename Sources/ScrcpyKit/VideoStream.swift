import Foundation

public enum VideoPacket: Equatable, Sendable {
    /// Bắt đầu phiên hình mới (lúc kết nối hoặc khi xoay máy).
    case session(VideoSize)
    /// SPS/PPS dạng Annex B.
    case config(Data)
    case frame(Data, ptsMicros: UInt64, isKeyFrame: Bool)
}

public enum VideoPacketReader {
    static let maxPacketSize = 64 << 20

    /// `read(n)` phải trả về đúng n byte hoặc throw.
    public static func next(_ read: (Int) throws -> Data) throws -> VideoPacket {
        let header = try read(12)
        let first = header.readBE(UInt64.self, at: 0)
        let last = Int(header.readBE(UInt32.self, at: 8))
        if first & (1 << 63) != 0 {
            return .session(VideoSize(width: Int(first & 0xFFFF_FFFF), height: last))
        }
        guard last > 0, last <= maxPacketSize else {
            throw ScrcpyError.protocolError("invalid video packet size: \(last)")
        }
        let payload = try read(last)
        if first & (1 << 62) != 0 { return .config(payload) }
        return .frame(payload, ptsMicros: first & ((1 << 61) - 1), isKeyFrame: first & (1 << 61) != 0)
    }
}

/// Android gửi H.264 dạng Annex B (start code), còn VideoToolbox cần độ dài 4 byte trước mỗi NAL.
public enum H264 {
    public static func nalUnits(_ data: Data) -> [Data] {
        let ranges: [Range<Int>] = data.withUnsafeBytes { (b: UnsafeRawBufferPointer) in
            var result: [Range<Int>] = []
            var start = -1
            var i = 0
            let n = b.count
            func close(_ end: Int) {
                guard start >= 0 else { return }
                var e = end
                while e > start && b[e - 1] == 0 { e -= 1 } // số 0 đệm hoặc start code 4 byte
                if e > start { result.append(start..<e) }
            }
            while i + 2 < n {
                if b[i + 2] > 1 {
                    i += 3
                } else if b[i] == 0 && b[i + 1] == 0 && b[i + 2] == 1 {
                    close(i)
                    start = i + 3
                    i += 3
                } else {
                    i += 1
                }
            }
            close(n)
            return result
        }
        return ranges.map { data.subdata(in: data.startIndex + $0.lowerBound..<data.startIndex + $0.upperBound) }
    }

    public static func parameterSets(_ config: Data) -> (sps: Data, pps: Data)? {
        let units = nalUnits(config)
        guard let sps = units.first(where: { $0[$0.startIndex] & 0x1F == 7 }),
              let pps = units.first(where: { $0[$0.startIndex] & 0x1F == 8 }) else { return nil }
        return (sps, pps)
    }

    public static func lengthPrefixed(_ annexB: Data) -> Data {
        var out = Data(capacity: annexB.count + 16)
        for nal in nalUnits(annexB) {
            out.appendBE(UInt32(nal.count))
            out.append(nal)
        }
        return out
    }
}
