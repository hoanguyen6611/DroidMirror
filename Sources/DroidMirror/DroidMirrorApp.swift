import AppKit
import ScrcpyKit
import SwiftUI

@main
struct DroidMirrorApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = DeviceListModel()

    var body: some Scene {
        WindowGroup("DroidMirror") {
            DeviceListView(model: model)
        }
        .defaultSize(width: 460, height: 340)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Cần khi chạy bằng `swift run` (không có bundle .app).
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@MainActor
final class DeviceListModel: ObservableObject {
    @Published var devices: [AndroidDevice] = []
    @Published var error: String?
    private var windows: [MirrorWindowController] = []

    /// Hỏi adb mỗi 2 giây; tự dừng khi cửa sổ danh sách đóng.
    func poll() async {
        while !Task.isCancelled {
            let result = await Task.detached { Result { try ADB.locate().devices() } }.value
            switch result {
            case let .success(list):
                devices = list
                error = nil
            case let .failure(failure):
                devices = []
                error = failure.localizedDescription
            }
            try? await Task.sleep(nanoseconds: 2_000_000_000)
        }
    }

    func open(_ device: AndroidDevice, app: String?) {
        do {
            let adb = try ADB.locate()
            let server = try Self.locateServer()
            var options = SessionOptions()
            options.virtualDisplayApp = app
            let controller = MirrorWindowController(adb: adb, server: server, device: device, options: options)
            controller.onClose = { [weak self] closed in
                // Đợi AppKit đóng xong cửa sổ rồi mới giải phóng.
                DispatchQueue.main.async { self?.windows.removeAll { $0 === closed } }
            }
            windows.append(controller)
            controller.show()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private static func locateServer() throws -> URL {
        let packageRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        var candidates = [URL]()
        if let custom = ProcessInfo.processInfo.environment["SCRCPY_SERVER_PATH"] {
            candidates.append(URL(fileURLWithPath: custom))
        }
        if let bundled = Bundle.main.url(forResource: "scrcpy-server", withExtension: nil) {
            candidates.append(bundled)
        }
        candidates.append(packageRoot.appendingPathComponent("Vendor/scrcpy-server"))
        guard let found = candidates.first(where: { FileManager.default.fileExists(atPath: $0.path) }) else {
            throw ScrcpyError.serverNotFound
        }
        return found
    }
}

struct DeviceListView: View {
    @ObservedObject var model: DeviceListModel
    @AppStorage("virtualDisplayPackage") private var packageName = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if model.devices.isEmpty {
                Text("No devices. Connect a phone by USB and turn on USB debugging.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(model.devices) { device in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(device.model)
                            Text(device.isReady ? device.serial : "\(device.serial) (\(device.state))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Open App") { model.open(device, app: trimmedPackage) }
                            .disabled(!device.isReady || trimmedPackage.isEmpty)
                        Button("Mirror") { model.open(device, app: nil) }
                            .disabled(!device.isReady)
                    }
                }
            }
            TextField("Package for \"Open App\", e.g. com.android.settings", text: $packageName)
                .textFieldStyle(.roundedBorder)
            if let error = model.error {
                Text(error).foregroundStyle(.red).textSelection(.enabled)
            }
        }
        .padding()
        .task { await model.poll() }
    }

    private var trimmedPackage: String { packageName.trimmingCharacters(in: .whitespacesAndNewlines) }
}
