// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CheTelegramAllMCP",
    // macOS 26 has the Swift libraries the build would otherwise link for
    // back-deployment (libswiftCompatibilitySpan), which the release does not
    // ship (PsychQuant/che-msg#91). Written as a string: .v26 needs
    // swift-tools-version 6.2, whose default language mode is Swift 6.
    platforms: [.macOS("26.0")],
    products: [
        .library(name: "TelegramAllLib", targets: ["TelegramAllLib"]),
        .library(name: "CheTelegramAllMCPCore", targets: ["CheTelegramAllMCPCore"]),
        .executable(name: "telegram-all", targets: ["telegram-all"]),
    ],
    dependencies: [
        .package(url: "https://github.com/PsychQuant/che-mcp-kit-swift.git", .upToNextMinor(from: "0.3.0")),
        .package(url: "https://github.com/Swiftgram/TDLibKit.git", exact: "1.5.2-tdlib-1.8.60-cb863c16"),
        .package(url: "https://github.com/Swiftgram/TDLibFramework.git", exact: "1.8.60-cb863c16"),
        .package(url: "https://github.com/apple/swift-argument-parser.git", from: "1.5.0"),
    ],
    targets: [
        .target(
            name: "CTDLibSQLite",
            path: "Sources/CTDLibSQLite"
        ),
        // Swift 5 mode, with the command line and the tests: TDLibKit has no Sendable types. The MCP server is in Swift 6 mode.
        .target(
            name: "TelegramAllLib",
            dependencies: [
                "CTDLibSQLite",
                .product(name: "TDLibKit", package: "TDLibKit"),
                .product(name: "TDLibFramework", package: "TDLibFramework"),
            ],
            path: "Sources/TelegramAllLib",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .target(
            name: "CheTelegramAllMCPCore",
            dependencies: [
                "TelegramAllLib",
                .product(name: "CheMCPKit", package: "che-mcp-kit-swift"),
            ],
            path: "Sources/CheTelegramAllMCPCore"
        ),
        .executableTarget(
            name: "CheTelegramAllMCP",
            dependencies: ["CheTelegramAllMCPCore", "TelegramAllLib"],
            path: "Sources/CheTelegramAllMCP"
        ),
        .executableTarget(
            name: "telegram-all",
            dependencies: [
                "TelegramAllLib",
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
            ],
            path: "Sources/telegram-all",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "TelegramAllLibTests",
            dependencies: ["TelegramAllLib", "CTDLibSQLite", "CheTelegramAllMCPCore"],
            path: "Tests/TelegramAllLibTests",
            resources: [.copy("Fixtures")],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "E2ETests",
            dependencies: ["TelegramAllLib", "CheTelegramAllMCPCore"],
            path: "Tests/E2ETests",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "TelegramAllCLITests",
            dependencies: ["telegram-all", "TelegramAllLib"],
            path: "Tests/TelegramAllCLITests",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "CheTelegramAllMCPTests",
            dependencies: ["CheTelegramAllMCPCore", "TelegramAllLib"],
            path: "Tests/CheTelegramAllMCPTests",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
