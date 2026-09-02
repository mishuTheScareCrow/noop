// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "StrandSync",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [.library(name: "StrandSync", targets: ["StrandSync"])],
    dependencies: [
        .package(path: "../WhoopStore"),
    ],
    targets: [
        .target(name: "StrandSync", dependencies: ["WhoopStore"]),
        .testTarget(name: "StrandSyncTests", dependencies: ["StrandSync", "WhoopStore"]),
    ]
)
