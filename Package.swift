// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "Pomo",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "PomoCore",
            targets: ["PomoCore"]
        ),
        .executable(
            name: "Pomo",
            targets: ["Pomo"]
        )
    ],
    targets: [
        .target(
            name: "PomoCore",
            path: "Sources/PomoCore"
        ),
        .executableTarget(
            name: "Pomo",
            dependencies: ["PomoCore"],
            path: "Sources/Pomo"
        ),
        .testTarget(
            name: "PomoCoreTests",
            dependencies: ["PomoCore"],
            path: "Tests/PomoCoreTests"
        )
    ]
)
