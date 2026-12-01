// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "PluginShelf",
    platforms: [.macOS("15.0")],
    products: [.executable(name: "PluginShelf", targets: ["PluginShelf"])],
    dependencies: [.package(path: "InstallerShelf")],
    targets: [
        .target(name: "RackCore"),
        .executableTarget(name: "PluginShelf", dependencies: [
            "RackCore",
            .product(name: "InstallerShelfCore", package: "InstallerShelf"),
            .product(name: "InstallerShelfWorkflow", package: "InstallerShelf")
        ]),
        .testTarget(name: "RackCoreTests", dependencies: ["RackCore"]),
        .testTarget(name: "PluginShelfTests", dependencies: [
            "PluginShelf", "RackCore",
            .product(name: "InstallerShelfCore", package: "InstallerShelf"),
            .product(name: "InstallerShelfWorkflow", package: "InstallerShelf")
        ])
    ]
)
