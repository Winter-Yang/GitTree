// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "GitTree",
    defaultLocalization: "zh-Hans",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "GitTree", targets: ["GitTree"]),
        .library(name: "GitTreeCore", targets: ["GitTreeCore"])
    ],
    targets: [
        .target(
            name: "GitTreeCore",
            path: "Sources/GitTreeCore"
        ),
        .executableTarget(
            name: "GitTree",
            dependencies: ["GitTreeCore"],
            path: "Sources/GitTree",
            linkerSettings: [.linkedFramework("Security")]
        ),
        .testTarget(
            name: "GitTreeCoreTests",
            dependencies: ["GitTreeCore"],
            path: "Tests/GitTreeCoreTests"
        )
    ]
)