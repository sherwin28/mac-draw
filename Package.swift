// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MacDraw",
    platforms: [.macOS(.v13)],
    targets: [
        // Core annotation logic: strokes, rendering, document state.
        // Kept separate from the UI so it can be unit tested.
        .target(
            name: "MacDrawCore",
            path: "Sources/MacDrawCore",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        // The application: overlay window, toolbar, hotkey.
        .executableTarget(
            name: "MacDraw",
            dependencies: ["MacDrawCore"],
            path: "Sources/MacDraw",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .testTarget(
            name: "MacDrawTests",
            dependencies: ["MacDrawCore"],
            path: "Tests/MacDrawTests",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        )
    ]
)
