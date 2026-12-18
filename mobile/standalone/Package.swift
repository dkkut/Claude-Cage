// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "CageStandaloneCore",
    platforms: [.iOS(.v17)],
    products: [
        .library(name: "CageStandaloneCore", targets: ["CageStandaloneCore"])
    ],
    targets: [
        .target(name: "CageStandaloneCore"),
        .testTarget(name: "CageStandaloneCoreTests", dependencies: ["CageStandaloneCore"])
    ]
)
