// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "TunerCore",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "TunerCore", targets: ["TunerCore"]),
    ],
    targets: [
        .target(name: "TunerCore"),
        .testTarget(name: "TunerCoreTests", dependencies: ["TunerCore"]),
    ]
)
