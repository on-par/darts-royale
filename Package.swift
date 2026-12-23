// swift-tools-version:5.9
import PackageDescription

// The simulation core builds and tests on macOS without a simulator: `swift test`.
// The iOS app (project.yml) compiles the same sources directly.
let package = Package(
    name: "DartsCore",
    platforms: [.macOS(.v13), .iOS(.v17)],
    products: [.library(name: "DartsCore", targets: ["DartsCore"])],
    targets: [
        .target(name: "DartsCore", path: "Sources/Core"),
        .testTarget(name: "CoreTests", dependencies: ["DartsCore"], path: "Tests/CoreTests"),
    ]
)
