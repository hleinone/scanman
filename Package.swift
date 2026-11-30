// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Scanman",
    platforms: [.macOS(.v14)],
    dependencies: [
        // CommonMark + GitHub Flavored Markdown (cmark-gfm), for the preview and exports.
        .package(url: "https://github.com/swiftlang/swift-markdown.git", from: "0.7.3"),
    ],
    targets: [
        .executableTarget(
            name: "Scanman",
            dependencies: [.product(name: "Markdown", package: "swift-markdown")],
            path: "Sources/Scanman"
        ),
        .testTarget(
            name: "ScanmanTests",
            dependencies: ["Scanman"],
            path: "Tests/ScanmanTests"
        ),
    ]
)
