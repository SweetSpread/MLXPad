// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "MLXPad",
    platforms: [
        .macOS(.v14)
    ],
    targets: [
        .executableTarget(
            name: "MLXPad",
            path: "Sources",
            exclude: ["request_logger_proxy.py"]
        )
    ]
)
