// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "NetScope",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "NetScope", targets: ["NetScope"]),
        .library(name: "NetScopeKit", targets: ["NetScopeKit"]),
    ],
    targets: [
        .target(
            name: "NetScopeKit",
            resources: [.copy("Resources/oui.json")]
        ),
        .executableTarget(
            name: "NetScope",
            dependencies: ["NetScopeKit"]
        ),
        .testTarget(
            name: "NetScopeKitTests",
            dependencies: ["NetScopeKit"]
        ),
    ]
)
