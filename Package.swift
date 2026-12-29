// swift-tools-version: 6.4

import PackageDescription

/// Applies to every target. The Swift 6 language mode (strict concurrency) already comes with
/// the tools version above.
let swiftSettings: [SwiftSetting] = [
    .enableUpcomingFeature("InferIsolatedConformances"),
    .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
]

let package = Package(
    name: "Passgate",
    // Only the macOS targets need this. `passgate-remote` also builds for Linux with the
    // Static Linux SDK: `swift build -c release --swift-sdk x86_64-swift-linux-musl --product passgate-remote`.
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "passgate", targets: ["PassgateCLI"]),
        // What SUDO_ASKPASS points to: sudo cannot pass arguments, so it needs its own program.
        .executable(name: "passgate-askpass", targets: ["PassgateAskpassCLI"]),
        // The askpass helper for servers (Linux). Talks to `passgate agent` on the Mac.
        .executable(name: "passgate-remote", targets: ["PassgateRemoteCLI"]),
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-argument-parser", from: "1.5.0"),
    ],
    targets: [
        // Platform neutral, no Foundation: exit codes and the wire protocol between
        // `passgate-remote` on a server and `passgate agent` on the Mac.
        .target(
            name: "PassgateWire",
            swiftSettings: swiftSettings
        ),
        // Logic without UI: prompt, retries, process tree, ssh host, setup files. macOS only.
        .target(
            name: "PassgateCore",
            dependencies: ["PassgateWire"],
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
        // `launch_activate_socket` from <launch.h>, which Swift does not import on its own.
        .systemLibrary(
            name: "CLaunch",
            path: "Sources/CLaunch"
        ),
        // `passgate agent`: answers requests from servers on a launchd socket.
        .target(
            name: "PassgateAgent",
            dependencies: ["PassgateCore", "PassgateUI", "PassgateAskpass", "PassgateWire", "CLaunch"],
            swiftSettings: swiftSettings
        ),
        // The `passgate` executable and its subcommands.
        .executableTarget(
            name: "PassgateCLI",
            dependencies: [
                "PassgateCore",
                "PassgateAskpass",
                "PassgateAgent",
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
        // The logic of `passgate-remote`, only libc and PassgateWire, so it builds for Linux.
        .target(
            name: "PassgateRemote",
            dependencies: ["PassgateWire"],
            swiftSettings: swiftSettings
        ),
        // `passgate-remote`, deliberately without Argument Parser (same reason as passgate-askpass).
        .executableTarget(
            name: "PassgateRemoteCLI",
            dependencies: ["PassgateRemote"],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "PassgateWireTests",
            dependencies: ["PassgateWire"],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "PassgateCoreTests",
            dependencies: ["PassgateCore"],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "PassgateRemoteTests",
            dependencies: ["PassgateRemote", "PassgateWire"],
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
