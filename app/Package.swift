// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "tur",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [.library(name: "TurCore", targets: ["TurCore"])],
    targets: [
        .target(name: "TurCore"),
        .executableTarget(name: "Tur", dependencies: ["TurCore"]),
        .testTarget(name: "TurCoreTests", dependencies: ["TurCore"]),
    ]
)
