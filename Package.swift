// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "KaiClip",
    platforms: [.macOS(.v13)],
    targets: [
        // クリップボードの読み取りと監視（テスト可能な部分）
        .target(
            name: "KaiClipCore",
            path: "Sources/KaiClipCore"
        ),
        .executableTarget(
            name: "KaiClip",
            dependencies: ["KaiClipCore"],
            path: "Sources/KaiClip",
            linkerSettings: [
                .linkedFramework("Carbon"),
                .linkedFramework("ServiceManagement"),
            ]
        ),
        .testTarget(
            name: "KaiClipCoreTests",
            dependencies: ["KaiClipCore"],
            path: "Tests/KaiClipCoreTests"
        ),
    ]
)
