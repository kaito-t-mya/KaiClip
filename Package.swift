// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "KaiClip",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "KaiClip",
            path: "Sources/KaiClip",
            linkerSettings: [
                .linkedFramework("Carbon"),
                .linkedFramework("ServiceManagement"),
            ]
        )
    ]
)
