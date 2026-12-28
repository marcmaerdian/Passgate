// swift-tools-version: 6.4

import PackageDescription

/// Gilt für alle Ziele. Der Swift-6-Sprachmodus (strikte Nebenläufigkeit) kommt schon über die
/// Tools-Version oben.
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
        // Logik ohne Oberfläche: Exit-Codes, Prompt, Wiederholung, Prozessbaum.
        .target(
            name: "PassgateCore",
            swiftSettings: swiftSettings
        ),
        // Das Panel (AppKit).
        .target(
            name: "PassgateUI",
            dependencies: ["PassgateCore"],
            swiftSettings: swiftSettings
        ),
        // Das Programm `passgate` mit seinen Befehlen.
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
