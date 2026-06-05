// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "AutoMount",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "AutoMountKit"),
        .executableTarget(
            name: "automount",
            dependencies: ["AutoMountKit"]
        ),
        .testTarget(
            name: "AutoMountKitTests",
            dependencies: ["AutoMountKit"]
        ),
    ]
)
