// swift-tools-version: 5.9
// SPDX-License-Identifier: GPL-3.0-or-later

import PackageDescription

let package = Package(
    name: "OrionPersonalAIOSS",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(name: "OrionLite", targets: ["OrionLite"]),
        .library(name: "OrionHarnesses", targets: ["OrionHarnesses"]),
        .library(name: "OrionTTS", targets: ["OrionTTS"]),
        .library(name: "OrionGUI", targets: ["OrionGUI"])
    ],
    targets: [
        .target(
            name: "OrionLite",
            path: "orion-lite",
            exclude: ["LICENSE", "README.md"]
        ),
        .target(
            name: "OrionHarnesses",
            dependencies: ["OrionLite"],
            path: "harnesses",
            exclude: ["LICENSE", "README.md"]
        ),
        .target(
            name: "OrionTTS",
            path: "tts",
            exclude: ["LICENSE", "README.md"],
            resources: [
                .copy("voices")
            ]
        ),
        .target(
            name: "OrionGUI",
            dependencies: ["OrionLite", "OrionHarnesses", "OrionTTS"],
            path: "gui",
            exclude: ["LICENSE", "README.md", "Apps/LICENSE"]
        ),
        .testTarget(
            name: "OrionLiteTests",
            dependencies: ["OrionLite"],
            path: "Tests/OrionLiteTests"
        ),
        .testTarget(
            name: "OrionHarnessesTests",
            dependencies: ["OrionHarnesses", "OrionLite", "OrionTTS"],
            path: "Tests/OrionHarnessesTests"
        )
    ]
)
