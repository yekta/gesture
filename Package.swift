// swift-tools-version:6.0
import PackageDescription

// The app and its command line tool are named GestureApp and GestureCLI here, since "Gesture" and
// "gesture" are one file on a Mac's disk. scripts/build-app.sh gives them their names.
let package = Package(
    name: "Gesture",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "GestureApp", targets: ["GestureApp"]),
        .executable(name: "GestureCLI", targets: ["GestureCLI"]),
    ],
    targets: [
        .target(name: "CMultitouch"),
        .target(name: "GestureCore", linkerSettings: [.linkedLibrary("sqlite3")]),
        .executableTarget(name: "GestureApp", dependencies: ["GestureCore", "CMultitouch"]),
        .executableTarget(name: "GestureCLI", dependencies: ["GestureCore"]),
        .testTarget(name: "GestureCoreTests", dependencies: ["GestureCore"]),
    ],
    swiftLanguageModes: [.v5]
)
