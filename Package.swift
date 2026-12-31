// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Tack",
    defaultLocalization: "zh-Hans",
    platforms: [
        .macOS(.v26)
    ],
    products: [
        .library(name: "TackCore", targets: ["TackCore"]),
        .executable(name: "Tack", targets: ["Tack"]),
        .executable(name: "tack-cli", targets: ["TackCLI"]),
    ],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.11.1"),
    ],
    targets: [
        .target(
            name: "TackCore",
            path: "Sources/TackCore",
            linkerSettings: [
                .linkedLibrary("sqlite3")
            ]
        ),
        .executableTarget(
            name: "Tack",
            dependencies: [
                "TackCore",
                .product(name: "Sparkle", package: "Sparkle"),
            ],
            path: "Sources/Tack",
            linkerSettings: [
                .unsafeFlags([
                    "-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks",
                    "-Xlinker", "-rpath", "-Xlinker", "@executable_path",
                    "-Xlinker", "-dead_strip"
                ])
            ]
        ),
        .executableTarget(
            name: "TackCLI",
            dependencies: ["TackCore"],
            path: "Sources/TackCLI",
            linkerSettings: [
                .unsafeFlags([
                    "-Xlinker", "-dead_strip"
                ])
            ]
        ),
        .testTarget(
            name: "TackCoreTests",
            dependencies: ["TackCore"],
            path: "Tests/TackCoreTests"
        ),
    ]
)
