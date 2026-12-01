// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "PluginShelf",
    platforms: [.macOS("15.0")],
    products: [.executable(name: "PluginShelf", targets: ["PluginShelf"])],
    targets: [
        .target(name: "RackCore"),
        .systemLibrary(name: "CArchive"),
        .target(name: "InstallerShelfCore", dependencies: ["CArchive"]),
        .target(name: "InstallerShelfWorkflow", dependencies: ["InstallerShelfCore"]),
        .executableTarget(name: "PluginShelf", dependencies: ["RackCore", "InstallerShelfCore", "InstallerShelfWorkflow"]),
        .testTarget(name: "InstallerShelfTests", dependencies: ["InstallerShelfCore", "InstallerShelfWorkflow"]),
        .testTarget(name: "RackCoreTests", dependencies: ["RackCore"]),
        .testTarget(name: "PluginShelfTests", dependencies: ["PluginShelf", "RackCore", "InstallerShelfCore", "InstallerShelfWorkflow"])
    ]
)
