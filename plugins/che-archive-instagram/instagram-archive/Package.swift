// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "instagram-archive",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "instagram-archive", targets: ["instagram-archive"]),
    ],
    targets: [
        .target(name: "InstagramArchiveCore"),
        .executableTarget(name: "instagram-archive", dependencies: ["InstagramArchiveCore"]),
        .testTarget(
            name: "InstagramArchiveCoreTests",
            dependencies: ["InstagramArchiveCore"],
            exclude: ["fake-page.js"]
        ),
    ]
)
