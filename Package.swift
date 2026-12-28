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
        // What SUDO_ASKPASS points to: sudo cannot pass arguments, so it needs its own program.
        .executable(name: "passgate-askpass", targets: ["PassgateAskpassCLI"]),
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
        // The askpass flow, shared by both executables (an executable cannot depend on another).
        .target(
            name: "PassgateAskpass",
            dependencies: ["PassgateCore", "PassgateUI"],
            swiftSettings: swiftSettings
        ),
        // The `passgate` executable and its subcommands.
        .executableTarget(
            name: "PassgateCLI",
            dependencies: [
                "PassgateCore",
                "PassgateAskpass",
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
            ],
            swiftSettings: swiftSettings
        ),
        // `passgate-askpass`: only runs the flow, without Argument Parser.
        .executableTarget(
            name: "PassgateAskpassCLI",
            dependencies: ["PassgateAskpass"],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "PassgateCoreTests",
            dependencies: ["PassgateCore"],
            swiftSettings: swiftSettings
        ),
        // Opens real windows, so it only runs with PASSGATE_UI_TESTS=1 (see the tests).
        .testTarget(
            name: "PassgateUITests",
            dependencies: ["PassgateUI", "PassgateCore"],
            swiftSettings: swiftSettings
        ),
    ]
)
