// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "OpenInkCore",
    platforms: [.iOS("26.0"), .macOS("26.0")],
    products: [
        .library(name: "OpenInkCore", targets: ["OpenInkCore"]),
    ],
    targets: [
        .target(name: "OpenInkCore"),
        .testTarget(name: "OpenInkCoreTests", dependencies: ["OpenInkCore"]),
    ]
)
