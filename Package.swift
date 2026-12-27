// swift-tools-version:5.9
import PackageDescription

// ScrcpyKit: adb, socket, giao thức. Không phụ thuộc AppKit nên test được độc lập.
// DroidMirror: app macOS (cửa sổ, giải mã, chuột/phím).
var targets: [Target] = [
    .target(name: "ScrcpyKit"),
    .testTarget(name: "ScrcpyKitTests", dependencies: ["ScrcpyKit"]),
]
#if os(macOS)
targets.append(.executableTarget(name: "DroidMirror", dependencies: ["ScrcpyKit"]))
#endif

let package = Package(name: "DroidMirror", platforms: [.macOS(.v13)], targets: targets)
