// swift-tools-version: 6.0
import PackageDescription

// Platform-neutral core of Night TV: Plex API client, models, and selection logic.
// Builds and tests on Linux (`swift test`) and is consumed by the tvOS and iOS app in Xcode
// as a local package. No third-party dependencies.
let package = Package(
    name: "NightTVKit",
    platforms: [
        .iOS(.v18),
        .tvOS(.v18),
        .macOS(.v15),
    ],
    products: [
        .library(name: "NightTVKit", targets: ["NightTVKit"]),
    ],
    targets: [
        .target(name: "NightTVKit"),
        .testTarget(
            name: "NightTVKitTests",
            dependencies: ["NightTVKit"],
            resources: [.copy("Fixtures")]
        ),
    ]
)
