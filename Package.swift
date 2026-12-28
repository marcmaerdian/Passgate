// swift-tools-version: 6.4

import PackageDescription

/// Applies to every target. The Swift 6 language mode (strict concurrency) already comes with
/// the tools version above.
let swiftSettings: [SwiftSetting] = [
    .enableUpcomingFeature("ApproachableConcurrency"),
]

let package = Package(
    name: "Passgate",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "passgate", targets: ["PassgateCLI"]),
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-argument-parser", from: "1.5.0"),
    ],
    targets: [
        // Logic without UI: exit codes, prompt, retries, process tree.
        .target(
            name: "PassgateCore",
            swiftSettings: swiftSettings
        ),
        // The panel (AppKit).
        .target(
            name: "PassgateUI",
            dependencies: ["PassgateCore"],
            swiftSettings: swiftSettings
        ),
        // The `passgate` executable and its subcommands.
        .executableTarget(
            name: "PassgateCLI",
            dependencies: [
                "PassgateCore",
                "PassgateUI",
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
            ],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "PassgateCoreTests",
            dependencies: ["PassgateCore"],
            swiftSettings: swiftSettings
        ),
    ]
)
