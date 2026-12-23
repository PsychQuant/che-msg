// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CheLineMCP",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "CheLineMCP", targets: ["CheLineMCP"]),
        .executable(name: "line-capture", targets: ["LineCapture"]),
        .executable(name: "line-background", targets: ["LineBackground"]),
        .library(name: "LineLocalReader", targets: ["LineLocalReader"]),
        .library(name: "CheLineMCPCore", targets: ["CheLineMCPCore"]),
    ],
    dependencies: [
        .package(url: "https://github.com/modelcontextprotocol/swift-sdk.git", exact: "0.12.0"),
    ],
    targets: [
        .target(name: "LineLocalReader"),
        .target(name: "LineBackgroundKit", dependencies: ["LineLocalReader"]),
        .executableTarget(name: "LineBackground", dependencies: ["LineBackgroundKit"]),
        .testTarget(name: "LineBackgroundTests", dependencies: ["LineBackgroundKit", "LineLocalReader"]),
        .target(name: "LineChatKit", dependencies: ["LineLocalReader", "LineBackgroundKit"]),
        .target(name: "LineCaptureKit", dependencies: ["LineLocalReader", "LineChatKit"]),
        .executableTarget(name: "LineCapture", dependencies: ["LineCaptureKit"]),
        .testTarget(name: "LineCaptureTests", dependencies: ["LineCaptureKit", "LineChatKit", "LineLocalReader"]),
        .target(name: "CheLineMCPCore", dependencies: [
            "LineLocalReader", "LineChatKit", .product(name: "MCP", package: "swift-sdk"),
        ]),
        .executableTarget(name: "CheLineMCP", dependencies: ["CheLineMCPCore", "LineLocalReader"]),
        .testTarget(name: "LineLocalReaderTests", dependencies: ["LineLocalReader"]),
        .testTarget(name: "CheLineMCPCoreTests", dependencies: [
            "CheLineMCPCore", "LineLocalReader", "LineChatKit", .product(name: "MCP", package: "swift-sdk"),
        ]),
    ]
)
