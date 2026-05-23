// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "swift-agent-runtime",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .library(name: "SwiftAgentRuntime", targets: ["SwiftAgentRuntime"]),
    ],
    dependencies: [
        .package(url: "https://github.com/1amageek/swift-agent-mesh.git", branch: "main"),
    ],
    targets: [
        .target(
            name: "SwiftAgentRuntime",
            dependencies: [
                .product(name: "AgentMesh", package: "swift-agent-mesh"),
            ]
        ),
        .testTarget(
            name: "SwiftAgentRuntimeTests",
            dependencies: ["SwiftAgentRuntime"]
        ),
    ],
    swiftLanguageModes: [.v6]
)
