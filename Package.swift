// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Scanman",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Scanman",
            path: "Sources/Scanman"
        ),
        .testTarget(
            name: "ScanmanTests",
            dependencies: ["Scanman"],
            path: "Tests/ScanmanTests"
        ),
    ]
)
