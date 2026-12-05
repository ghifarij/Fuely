// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "FuelyCore",
    platforms: [.iOS(.v18), .watchOS(.v11)],
    products: [
        .library(name: "FuelyCore", targets: ["FuelyCore"]),
    ],
    targets: [
        .target(name: "FuelyCore"),
        .testTarget(name: "FuelyCoreTests", dependencies: ["FuelyCore"]),
        // XCTest performance tests; only in the FuelyPerformance scheme, not the normal test run
        // (docs/PERFORMANCE.md).
        .testTarget(name: "FuelyCorePerformanceTests", dependencies: ["FuelyCore"]),
    ]
)
