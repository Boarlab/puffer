// swift-tools-version:5.9
// The flutter-watchos CLI finds the plugin through this file, compiles Classes/*.m into a static archive that it force-loads into the watch app, and links the frameworks below.
import PackageDescription

let package = Package(
    name: "watch_bridge",
    platforms: [
        .watchOS("26.0"),
    ],
    products: [
        .library(name: "watch-bridge", targets: ["watch_bridge"]),
    ],
    targets: [
        .target(
            name: "watch_bridge",
            path: "Classes",
            publicHeadersPath: ".",
            cSettings: [
                .headerSearchPath("."),
            ],
            linkerSettings: [
                .linkedFramework("Foundation"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("MediaPlayer"),
                .linkedFramework("UIKit"),
            ]
        ),
    ]
)
