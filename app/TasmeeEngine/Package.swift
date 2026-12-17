// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "TasmeeEngine",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "TasmeeEngine", targets: ["TasmeeEngine"])],
    targets: [
        .target(name: "TasmeeEngine", swiftSettings: [.unsafeFlags(["-Ounchecked"])]),
        .executableTarget(name: "tasmee-cli", dependencies: ["TasmeeEngine"]),
        .testTarget(name: "TasmeeEngineTests", dependencies: ["TasmeeEngine"]),
    ]
)
