import AppKit
import ScrcpyKit
import SwiftUI

@MainActor
final class MirrorWindowController: NSObject, NSWindowDelegate {
    var onClose: ((MirrorWindowController) -> Void)?

    private let adb: ADB
    private let server: URL
    private let device: AndroidDevice
    private let options: SessionOptions
    private let window: NSWindow
    private let videoView = MirrorView(frame: NSRect(x: 0, y: 0, width: 360, height: 780))
    private let status = StatusModel()
    private var session: ScrcpySession?
    private var logTail = ""
    private var orientationIsPortrait: Bool?

    init(adb: ADB, server: URL, device: AndroidDevice, options: SessionOptions) {
        self.adb = adb
        self.server = server
        self.device = device
        self.options = options
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 360, height: 820),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        super.init()
        window.isReleasedWhenClosed = false
        window.title = options.virtualDisplayApp ?? device.model
        window.delegate = self
        window.contentView = NSHostingView(rootView: MirrorContent(videoView: videoView, status: status) { [weak self] in
            self?.run($0)
        })
        window.contentMinSize = NSSize(width: 240, height: 240)
        videoView.send = { [weak self] in self?.session?.send($0) }
        videoView.onDropFiles = { [weak self] in self?.install($0) }
    }

    func show() {
        window.setContentSize(NSSize(width: 360, height: 820))
        window.center()
        window.makeKeyAndOrderFront(nil)
        status.text = "Connecting…"

        // Sự kiện đến từ thread nền; main queue giữ nguyên thứ tự.
        let session = ScrcpySession(adb: adb, serverFile: server, serial: device.serial, options: options) { [weak self] event in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.handle(event) }
            }
        }
        self.session = session
        session.start()
    }

    private func handle(_ event: SessionEvent) {
        switch event {
        case let .connected(name):
            status.text = nil
            window.makeFirstResponder(videoView)
            if options.virtualDisplayApp == nil { window.title = name }
        case let .video(packet):
            if case let .session(size) = packet { resizeWindow(for: size) }
            videoView.handle(packet)
        case let .clipboard(text):
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        case let .log(text):
            print(text, terminator: "")
            logTail = String((logTail + text).suffix(600))
        case let .ended(error):
            session = nil
            guard let failure = error else { return }
            status.text = [failure.localizedDescription, logTail].filter { !$0.isEmpty }.joined(separator: "\n\n")
        }
    }

    /// Chỉ đổi kích thước lần đầu và khi xoay máy, để tôn trọng kích thước người dùng đã kéo.
    private func resizeWindow(for size: VideoSize) {
        guard size.width > 0, size.height > 0, let screen = window.screen ?? NSScreen.main else { return }
        let portrait = size.height >= size.width
        guard portrait != orientationIsPortrait else { return }
        orientationIsPortrait = portrait

        let limit = screen.visibleFrame.size
        let available = NSSize(width: limit.width * 0.8, height: limit.height * 0.85 - MirrorContent.barHeight)
        let scale = min(available.width / CGFloat(size.width), available.height / CGFloat(size.height), 1)
        window.setContentSize(NSSize(width: CGFloat(size.width) * scale,
                                     height: CGFloat(size.height) * scale + MirrorContent.barHeight))
        window.center()
    }

    private func run(_ action: MirrorAction) {
        window.makeFirstResponder(videoView)
        switch action {
        case .back: press(AndroidKey.back)
        case .home: press(AndroidKey.home)
        case .recents: press(AndroidKey.appSwitch)
        case .rotate: session?.send(.rotateDevice)
        case .screenOff: session?.send(.setDisplayPower(false))
        case .screenshot: takeScreenshot()
        }
    }

    private func press(_ keycode: Int32) {
        session?.send(.keycode(action: .down, keycode: keycode))
        session?.send(.keycode(action: .up, keycode: keycode))
    }

    // MARK: - Tiện ích cho tester

    private func takeScreenshot() {
        let adb = self.adb, serial = device.serial
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let file = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Desktop/Android \(formatter.string(from: Date())).png")
        runInBackground(start: "Taking screenshot…", done: "Saved \(file.lastPathComponent) to Desktop") {
            try adb.screenshotPNG(serial: serial).write(to: file)
        }
    }

    private func install(_ files: [URL]) {
        let adb = self.adb, serial = device.serial
        runInBackground(start: "Installing \(files.map(\.lastPathComponent).joined(separator: ", "))…", done: "Installed") {
            for file in files { try adb.install(apk: file, serial: serial) }
        }
    }

    private func runInBackground(start: String, done: String, _ work: @escaping @Sendable () throws -> Void) {
        status.toast = start
        Task {
            let result = await Task.detached { Result { try work() } }.value
            let message: String
            switch result {
            case .success: message = done
            case let .failure(error): message = error.localizedDescription
            }
            status.toast = message
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            if status.toast == message { status.toast = nil }
        }
    }

    func windowWillClose(_ notification: Notification) {
        session?.stop()
        onClose?(self)
    }
}

enum MirrorAction { case back, home, recents, rotate, screenOff, screenshot }

@MainActor
final class StatusModel: ObservableObject {
    @Published var text: String?
    @Published var toast: String?
}

struct MirrorContent: View {
    static let barHeight: CGFloat = 40
    let videoView: MirrorView
    @ObservedObject var status: StatusModel
    let perform: (MirrorAction) -> Void

    var body: some View {
        VStack(spacing: 0) {
            VideoContainer(view: videoView)
                .overlay {
                    if let text = status.text {
                        Text(text).textSelection(.enabled).foregroundStyle(.white).padding()
                    }
                }
                .overlay(alignment: .bottom) {
                    if let toast = status.toast {
                        Text(toast).font(.callout).padding(8)
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                            .padding(8)
                    }
                }
            HStack {
                button("chevron.backward", "Back", .back)
                button("circle", "Home", .home)
                button("square.on.square", "Recent apps", .recents)
                Spacer()
                button("rotate.right", "Rotate", .rotate)
                button("moon", "Turn off phone screen, keep mirroring", .screenOff)
                button("camera", "Save screenshot to Desktop", .screenshot)
            }
            .buttonStyle(.borderless)
            .padding(.horizontal, 12)
            .frame(height: Self.barHeight)
        }
    }

    private func button(_ symbol: String, _ label: String, _ action: MirrorAction) -> some View {
        Button { perform(action) } label: { Image(systemName: symbol) }
            .help(label)
            .accessibilityLabel(label)
    }
}

private struct VideoContainer: NSViewRepresentable {
    let view: MirrorView
    func makeNSView(context: Context) -> MirrorView { view }
    func updateNSView(_ nsView: MirrorView, context: Context) {}
}
