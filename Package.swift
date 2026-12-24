// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "RemotionEditor",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "SharedCore", targets: ["SharedCore"]),
        .executable(name: "RemotionEditorApp", targets: ["RemotionEditorApp"]),
        .executable(name: "remotion-editor-mcp", targets: ["RemotionEditorMCP"]),
    ],
    targets: [
        .target(
            name: "SharedCore",
            dependencies: []
        ),
        .executableTarget(
            name: "RemotionEditorApp",
            dependencies: ["SharedCore"]
        ),
        .executableTarget(
            name: "RemotionEditorMCP",
            dependencies: ["SharedCore"]
        ),
        .testTarget(
            name: "SharedCoreTests",
            dependencies: ["SharedCore"]
        ),
    ]
)
