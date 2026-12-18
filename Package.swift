// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "apple-image-mcp",
    platforms: [.macOS("27.0")],
    targets: [
        .target(name: "ImageMCPCore"),
        .executableTarget(
            name: "apple-image-mcp",
            dependencies: ["ImageMCPCore"],
            linkerSettings: [
                .unsafeFlags([
                    "-Xlinker", "-sectcreate",
                    "-Xlinker", "__TEXT",
                    "-Xlinker", "__info_plist",
                    "-Xlinker", "Resources/Info.plist",
                ])
            ]
        ),
        .testTarget(name: "ImageMCPCoreTests", dependencies: ["ImageMCPCore"]),
    ]
)
