// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "OpenRouterSpend",
    platforms: [
        .macOS(.v14)
    ],
    targets: [
        .executableTarget(
            name: "OpenRouterSpend",
            path: "Sources/OpenRouterSpend"
        )
    ]
)