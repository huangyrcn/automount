// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "KeyMount",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "KeyMountKit"),
        .executableTarget(
            name: "keymount",
            dependencies: ["KeyMountKit"]
        ),
        .testTarget(
            name: "KeyMountKitTests",
            dependencies: ["KeyMountKit"]
        ),
    ]
)
