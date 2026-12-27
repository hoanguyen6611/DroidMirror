import AppKit
import AVFoundation
import ScrcpyKit

/// Hiện video và chuyển chuột/bàn phím thành thông điệp điều khiển.
final class MirrorView: NSView {
    var send: ((ControlMessage) -> Void)?
    var onDropFiles: (([URL]) -> Void)?

    private let displayLayer = AVSampleBufferDisplayLayer()
    private var videoSize: VideoSize?
    private var format: CMVideoFormatDescription?
    private var needsKeyFrame = true
    private var isTouching = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        displayLayer.videoGravity = .resizeAspect
        displayLayer.frame = bounds
        layer?.addSublayer(displayLayer)
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var isFlipped: Bool { true } // gốc tọa độ trên-trái, giống Android
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        displayLayer.frame = bounds
        CATransaction.commit()
    }

    // MARK: - Video

    func handle(_ packet: VideoPacket) {
        switch packet {
        case let .session(size):
            videoSize = size
            isTouching = false
        case let .config(data):
            format = Self.makeFormat(data)
            needsKeyFrame = true
        case let .frame(data, _, isKeyFrame):
            show(data, isKeyFrame: isKeyFrame)
        }
    }

    private func show(_ annexB: Data, isKeyFrame: Bool) {
        if displayLayer.status == .failed {
            displayLayer.flush()
            needsKeyFrame = true
            if !isKeyFrame { send?(.resetVideo) }
        }
        guard let format, isKeyFrame || !needsKeyFrame,
              let sample = Self.makeSample(H264.lengthPrefixed(annexB), format: format) else { return }
        needsKeyFrame = false
        displayLayer.enqueue(sample)
    }

    private static func makeFormat(_ config: Data) -> CMVideoFormatDescription? {
        guard let sets = H264.parameterSets(config) else { return nil }
        let sps = [UInt8](sets.sps), pps = [UInt8](sets.pps)
        var format: CMVideoFormatDescription?
        sps.withUnsafeBufferPointer { s in
            pps.withUnsafeBufferPointer { p in
                let pointers = [s.baseAddress!, p.baseAddress!]
                let sizes = [s.count, p.count]
                _ = CMVideoFormatDescriptionCreateFromH264ParameterSets(
                    allocator: kCFAllocatorDefault, parameterSetCount: 2,
                    parameterSetPointers: pointers, parameterSetSizes: sizes,
                    nalUnitHeaderLength: 4, formatDescriptionOut: &format)
            }
        }
        return format
    }

    private static func makeSample(_ data: Data, format: CMVideoFormatDescription) -> CMSampleBuffer? {
        guard !data.isEmpty else { return nil }
        var newBlock: CMBlockBuffer?
        guard CMBlockBufferCreateWithMemoryBlock(
            allocator: kCFAllocatorDefault, memoryBlock: nil, blockLength: data.count,
            blockAllocator: kCFAllocatorDefault, customBlockSource: nil, offsetToData: 0,
            dataLength: data.count, flags: kCMBlockBufferAssureMemoryNowFlag,
            blockBufferOut: &newBlock) == kCMBlockBufferNoErr, let block = newBlock else { return nil }
        let copied = data.withUnsafeBytes {
            CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: block,
                                          offsetIntoDestination: 0, dataLength: data.count)
        }
        guard copied == kCMBlockBufferNoErr else { return nil }

        var newSample: CMSampleBuffer?
        var size = data.count
        guard CMSampleBufferCreateReady(
            allocator: kCFAllocatorDefault, dataBuffer: block, formatDescription: format,
            sampleCount: 1, sampleTimingEntryCount: 0, sampleTimingArray: nil,
            sampleSizeEntryCount: 1, sampleSizeArray: &size,
            sampleBufferOut: &newSample) == noErr, let sample = newSample else { return nil }

        // Hiện ngay khi giải mã xong, không đợi theo timestamp: độ trễ thấp nhất.
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true),
           CFArrayGetCount(attachments) > 0 {
            let dict = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(dict,
                                 Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                                 Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
        }
        return sample
    }

    // MARK: - Chuột

    /// Đổi tọa độ cửa sổ sang tọa độ khung hình. nil nếu bấm vào viền đen (trừ khi clamp).
    private func devicePoint(_ event: NSEvent, clamp: Bool = false) -> (x: Int, y: Int, size: VideoSize)? {
        guard let size = videoSize, size.width > 0, size.height > 0, bounds.width > 0, bounds.height > 0 else { return nil }
        let rect = AVMakeRect(aspectRatio: CGSize(width: size.width, height: size.height), insideRect: bounds)
        let point = convert(event.locationInWindow, from: nil)
        guard clamp || rect.contains(point) else { return nil }
        let x = Int((point.x - rect.minX) / rect.width * CGFloat(size.width))
        let y = Int((point.y - rect.minY) / rect.height * CGFloat(size.height))
        return (min(max(x, 0), size.width - 1), min(max(y, 0), size.height - 1), size)
    }

    private func touch(_ action: InputAction, _ event: NSEvent, clamp: Bool) {
        guard let p = devicePoint(event, clamp: clamp) else { return }
        send?(.touch(action: action, x: p.x, y: p.y, screen: p.size))
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        guard devicePoint(event) != nil else { return }
        isTouching = true
        touch(.down, event, clamp: false)
    }

    override func mouseDragged(with event: NSEvent) {
        if isTouching { touch(.move, event, clamp: true) }
    }

    override func mouseUp(with event: NSEvent) {
        guard isTouching else { return }
        isTouching = false
        touch(.up, event, clamp: true)
    }

    // Chuột phải: Quay lại (hoặc bật màn hình nếu đang tắt).
    override func rightMouseDown(with event: NSEvent) { send?(.backOrScreenOn(.down)) }
    override func rightMouseUp(with event: NSEvent) { send?(.backOrScreenOn(.up)) }

    override func scrollWheel(with event: NSEvent) {
        guard let p = devicePoint(event) else { return }
        let scale: CGFloat = event.hasPreciseScrollingDeltas ? 0.05 : 1
        let dx = Float(-event.scrollingDeltaX * scale), dy = Float(event.scrollingDeltaY * scale)
        guard dx != 0 || dy != 0 else { return }
        send?(.scroll(x: p.x, y: p.y, screen: p.size, horizontal: dx, vertical: dy))
    }

    // MARK: - Bàn phím

    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags
        if flags.contains(.command) { return super.keyDown(with: event) }
        if let key = AndroidKey.fromMac[event.keyCode] {
            send?(.keycode(action: .down, keycode: key, repeatCount: event.isARepeat ? 1 : 0,
                           metaState: AndroidKey.metaState(flags)))
            return
        }
        guard !flags.contains(.control), let text = event.characters, !text.isEmpty,
              !text.unicodeScalars.contains(where: { $0.value < 0x20 || (0xF700...0xF8FF).contains($0.value) }) else { return }
        if text.allSatisfy(\.isASCII) {
            send?(.text(text))
        } else {
            // Android không "gõ" được nhiều ký tự Unicode (ế, ộ...) nên dán qua clipboard.
            send?(.setClipboard(text: text, paste: true))
        }
    }

    override func keyUp(with event: NSEvent) {
        guard let key = AndroidKey.fromMac[event.keyCode] else { return }
        send?(.keycode(action: .up, keycode: key, metaState: AndroidKey.metaState(event.modifierFlags)))
    }

    /// Cmd+V (menu Edit > Paste).
    @objc func paste(_ sender: Any?) {
        guard let text = NSPasteboard.general.string(forType: .string) else { return }
        send?(.setClipboard(text: text, paste: true))
    }

    // MARK: - Kéo thả APK

    private func apks(_ info: NSDraggingInfo) -> [URL] {
        let urls = info.draggingPasteboard.readObjects(forClasses: [NSURL.self],
                                                       options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        return urls.filter { $0.pathExtension.lowercased() == "apk" }
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { apks(sender).isEmpty ? [] : .copy }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let files = apks(sender)
        guard !files.isEmpty else { return false }
        onDropFiles?(files)
        return true
    }
}

/// Mã phím Android (android.view.KeyEvent) và bảng đổi từ mã phím ảo của Mac.
enum AndroidKey {
    static let home: Int32 = 3, back: Int32 = 4, appSwitch: Int32 = 187

    static let fromMac: [UInt16: Int32] = [
        36: 66, 76: 160,                   // Return, Enter (bàn phím số)
        48: 61, 53: 111,                   // Tab, Esc
        51: 67, 117: 112,                  // Delete, Forward delete
        123: 21, 124: 22, 125: 20, 126: 19, // trái, phải, xuống, lên
        115: 122, 119: 123,                // Home, End
        116: 92, 121: 93,                  // Page Up, Page Down
    ]

    static func metaState(_ flags: NSEvent.ModifierFlags) -> Int32 {
        var meta: Int32 = 0
        if flags.contains(.shift) { meta |= 0x1 | 0x40 }
        if flags.contains(.option) { meta |= 0x02 | 0x10 }
        if flags.contains(.control) { meta |= 0x1000 | 0x2000 }
        return meta
    }
}
