// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "PluginShelf",
    platforms: [.macOS("15.0")],
    products: [.executable(name: "PluginShelf", targets: ["PluginShelf"])],
    targets: [
        .target(name: "RackCore"),
        .executableTarget(name: "PluginShelf", dependencies: ["RackCore"]),
        .testTarget(name: "RackCoreTests", dependencies: ["RackCore"]),
        .testTarget(name: "PluginShelfTests", dependencies: ["PluginShelf", "RackCore"])
    ]
)
