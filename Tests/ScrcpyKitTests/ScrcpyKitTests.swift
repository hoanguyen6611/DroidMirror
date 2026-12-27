import XCTest
@testable import ScrcpyKit

/// Các chuỗi byte mong đợi lấy từ app/tests/test_control_msg_serialize.c của scrcpy 5.2.
final class ScrcpyKitTests: XCTestCase {
    let screen = VideoSize(width: 1080, height: 1920)

    func testTouch() {
        let bytes = [UInt8](ControlMessage.touch(action: .down, x: 100, y: 200, screen: screen).serialized())
        let expected: [UInt8] = [
            2, 0, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF,
            0, 0, 0, 0x64, 0, 0, 0, 0xC8, 0x04, 0x38, 0x07, 0x80, 0xFF, 0xFF, 0, 0, 0, 1, 0, 0, 0, 1,
        ]
        XCTAssertEqual(bytes, expected)
    }

    func testScroll() {
        let message = ControlMessage.scroll(x: 260, y: 1026, screen: screen, horizontal: 16, vertical: -16)
        XCTAssertEqual([UInt8](message.serialized()), [
            3, 0, 0, 1, 4, 0, 0, 4, 2, 0x04, 0x38, 0x07, 0x80, 0x7F, 0xFF, 0x80, 0x00, 0, 0, 0, 0,
        ])
    }

    func testClipboard() {
        let message = ControlMessage.setClipboard(text: "hello, world!", paste: true)
        var expected: [UInt8] = [9, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 13]
        expected.append(contentsOf: "hello, world!".utf8)
        XCTAssertEqual([UInt8](message.serialized()), expected)
    }

    func testTextIsNotCutInsideACharacter() {
        let data = ControlMessage.text(String(repeating: "ế", count: 101)).serialized()
        XCTAssertEqual(data.count, 5 + 300)
        XCTAssertNotNil(String(data: data.dropFirst(5), encoding: .utf8))
    }

    func testVideoPackets() throws {
        var stream = Data([0x80, 0, 0, 0, 0, 0, 0x04, 0x38, 0, 0, 0x07, 0x80]) // session 1080x1920
        stream += Data([0x40, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0xAA]) // config
        stream += Data([0x20, 0, 0, 0, 0, 0, 0, 5, 0, 0, 0, 2, 0xBB, 0xCC]) // key frame, pts 5
        var offset = 0
        func read(_ n: Int) throws -> Data {
            defer { offset += n }
            return stream.subdata(in: offset..<offset + n)
        }
        XCTAssertEqual(try VideoPacketReader.next(read), .session(screen))
        XCTAssertEqual(try VideoPacketReader.next(read), .config(Data([0xAA])))
        XCTAssertEqual(try VideoPacketReader.next(read), .frame(Data([0xBB, 0xCC]), ptsMicros: 5, isKeyFrame: true))
        XCTAssertEqual(offset, stream.count)
    }

    func testAnnexB() {
        let data = Data([0, 0, 0, 1, 0x67, 1, 2, 0, 0, 0, 1, 0x68, 3, 0, 0, 1, 0x65, 0, 0, 3, 1])
        XCTAssertEqual(H264.nalUnits(data), [Data([0x67, 1, 2]), Data([0x68, 3]), Data([0x65, 0, 0, 3, 1])])
        XCTAssertEqual(H264.parameterSets(data)?.sps, Data([0x67, 1, 2]))
        XCTAssertEqual(H264.lengthPrefixed(Data([0, 0, 1, 0x65, 9])), Data([0, 0, 0, 2, 0x65, 9]))
    }

    func testDeviceList() {
        let output = """
        List of devices attached
        R5CT123        device usb:1-1 product:x model:SM_S918B device:y transport_id:1
        192.168.1.5:5555 unauthorized transport_id:2

        """
        let devices = ADB.parseDevices(output)
        XCTAssertEqual(devices.map(\.model), ["SM S918B", "192.168.1.5:5555"])
        XCTAssertEqual(devices.map(\.isReady), [true, false])
    }
}
