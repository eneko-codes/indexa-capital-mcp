// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "indexa-capital-mcp",
    platforms: [.macOS("26.0")],
    targets: [
        .target(name: "IndexaCapitalMCPCore"),
        .executableTarget(
            name: "indexa-capital-mcp",
            dependencies: ["IndexaCapitalMCPCore"],
            linkerSettings: [
                .unsafeFlags([
                    "-Xlinker", "-sectcreate",
                    "-Xlinker", "__TEXT",
                    "-Xlinker", "__info_plist",
                    "-Xlinker", "Resources/Info.plist",
                ])
            ]
        ),
        .testTarget(name: "IndexaCapitalMCPCoreTests", dependencies: ["IndexaCapitalMCPCore"]),
    ]
)
