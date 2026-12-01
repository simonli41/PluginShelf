// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "InstallerShelf",
    platforms: [.macOS("15.0")],
    products: [
        .executable(name: "InstallerShelf", targets: ["InstallerShelf"]),
        .library(name: "InstallerShelfCore", targets: ["InstallerShelfCore"]),
        .library(name: "InstallerShelfWorkflow", targets: ["InstallerShelfWorkflow"])
    ],
    targets: [
        .systemLibrary(name: "CArchive"),
        .target(name: "InstallerShelfCore", dependencies: ["CArchive"]),
        .target(name: "InstallerShelfWorkflow", dependencies: ["InstallerShelfCore"]),
        .executableTarget(name: "InstallerShelf", dependencies: ["InstallerShelfCore", "InstallerShelfWorkflow"]),
        .testTarget(name: "InstallerShelfTests", dependencies: ["InstallerShelfCore", "InstallerShelfWorkflow", "InstallerShelf"])
    ]
)
