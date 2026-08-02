// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "AutoCropper",
    platforms: [
        .macOS(.v14)
    ],
    targets: [
        .executableTarget(
            name: "AutoCropper",
            path: "Sources/AutoCropper",
            exclude: [
                "Resources/Info.plist",
                "Resources/.keep"
            ]
        )
    ]
)
