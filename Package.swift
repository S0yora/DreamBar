// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "DreamBar",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(
            name: "DreamBar",
            targets: ["DreamBar"]
        )
    ],
    dependencies: [
        .package(url: "https://github.com/sindresorhus/LaunchAtLogin", from: "5.0.0")
    ],
    targets: [
        .target(
            name: "NetTrafficStat",
            path: "Sources/NetTrafficStat"
        ),
        .executableTarget(
            name: "DreamBar",
            dependencies: [
                "NetTrafficStat",
                .product(name: "LaunchAtLogin", package: "LaunchAtLogin")
            ],
            path: "Sources/DreamBar",
            exclude: ["Info.plist", "DreamBar.entitlements"],
            resources: [
                .process("Resources")
            ]
        )
    ],
    cxxLanguageStandard: .cxx17
)
