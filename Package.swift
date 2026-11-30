// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "NativeLaunchpad",
    defaultLocalization: "zh_CN",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "LaunchpadCore",
            targets: ["LaunchpadCore"]
        ),
        .executable(
            name: "LaunchpadApp",
            targets: ["LaunchpadApp"]
        )
    ],
    targets: [
        .target(
            name: "LaunchpadCore",
            path: "Sources/LaunchpadCore",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("Carbon"),
                .linkedFramework("CoreImage"),
                .linkedFramework("CoreServices")
            ]
        ),
        .executableTarget(
            name: "LaunchpadApp",
            dependencies: ["LaunchpadCore"],
            path: "Sources/LaunchpadApp",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI")
            ]
        ),
        .testTarget(
            name: "LaunchpadCoreTests",
            dependencies: ["LaunchpadCore"],
            path: "Tests/LaunchpadCoreTests"
        )
    ]
)
