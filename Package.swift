// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "bnet-mac-permfix",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "PermfixCore"),
        .executableTarget(name: "bnet-mac-permfix", dependencies: ["PermfixCore"]),
        .testTarget(name: "PermfixCoreTests", dependencies: ["PermfixCore"]),
    ]
)
