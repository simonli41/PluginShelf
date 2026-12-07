import Foundation
import Testing
@testable import RackCore

@Test func receiptDiscoverySupportsALibraryAtTheVolumeRoot() async throws {
    let query = FixtureReceiptQueries()
    query.reinstallAudio(version: "1.0", payload: "Audio/Plug-Ins/VST3/Root.vst3/Contents/Info.plist")
    let scanner = Receipts(query: { try query.output($0) })
    let (rows, warnings) = try await scanner.discover(Layout(system: URL(fileURLWithPath: "/"))) { _, _ in }
    #expect(rows.first?.plugins == ["/Audio/Plug-Ins/VST3/Root.vst3"])
    #expect(warnings.isEmpty)
}

@Test func receiptListingRevalidatesReinstallsRemovalsAndLayouts() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let query = FixtureReceiptQueries()
    let scanner = Receipts(receiptDirectory: directory, query: { try query.output($0) })
    let databaseFiles = ["com.fixture.audio.plist", "com.fixture.audio.bom", "com.fixture.other.plist", "com.fixture.other.bom"]
    for name in databaseFiles { try Data(name.utf8).write(to: directory.appendingPathComponent(name)) }

    let cold = try await scanner.discover(Layout()) { _, _ in }
    #expect(cold.0.map(\.version) == ["1.0"])
    #expect(query.fileCalls == 2)
    let warm = try await scanner.discover(Layout()) { _, _ in }
    #expect(warm.0 == cold.0 && warm.1 == cold.1)
    #expect(query.fileCalls == 2)

    query.reinstallAudio(version: "2.0", payload: "Library/Audio/Plug-Ins/VST3/Second.vst3/Contents/Info.plist")
    try Data("replaced BOM".utf8).write(to: directory.appendingPathComponent("com.fixture.audio.bom"), options: .atomic)
    let installed = try await scanner.discover(Layout()) { _, _ in }
    #expect(query.fileCalls == 3 && installed.0.map(\.version) == ["2.0"])
    #expect(installed.0.first?.plugins.first?.hasSuffix("/Second.vst3") == true)

    let different = Layout(system: URL(fileURLWithPath: "/FixtureLibrary"))
    #expect(try await scanner.discover(different) { _, _ in }.0.isEmpty)
    #expect(query.fileCalls == 5)

    // An alternate receipt store or a missing BOM still uses pkgutil.
    try FileManager.default.removeItem(at: directory.appendingPathComponent("com.fixture.audio.bom"))
    try FileManager.default.createSymbolicLink(at: directory.appendingPathComponent("com.fixture.audio.bom"),
                                               withDestinationURL: directory.appendingPathComponent("com.fixture.other.bom"))
    _ = try await scanner.discover(Layout()) { _, _ in }
    _ = try await scanner.discover(Layout()) { _, _ in }
    #expect(query.fileCalls == 8)
    query.removeAudio()
    #expect(try await scanner.discover(Layout()) { _, _ in }.0.isEmpty)
    #expect(query.fileCalls == 8)
}

private final class FixtureReceiptQueries: @unchecked Sendable {
    private let lock = NSLock()
    private var active = true
    private var version = "1.0"
    private var payload = "Library/Audio/Plug-Ins/Components/First.component/Contents/Info.plist"
    private var reads = 0

    var fileCalls: Int { lock.withLock { reads } }

    func reinstallAudio(version: String, payload: String) {
        lock.withLock {
            self.version = version
            self.payload = payload
        }
    }

    func removeAudio() { lock.withLock { active = false } }

    func output(_ args: [String]) throws -> Data {
        try lock.withLock {
            let audioID = "com.fixture.audio"
            let otherID = "com.fixture.other"
            switch args.first {
            case "--pkgs-plist":
                return try PropertyListSerialization.data(fromPropertyList: active ? [audioID, otherID] : [otherID],
                                                           format: .xml, options: 0)
            case "--pkg-info-plist":
                let version = args.last == audioID ? self.version : "1.0"
                return try PropertyListSerialization.data(fromPropertyList: ["volume": "/", "install-location": "/",
                                                                             "pkg-version": version],
                                                           format: .xml, options: 0)
            case "--files":
                reads += 1
                return Data((args.last == audioID ? payload : "Applications/Other.app").utf8)
            default:
                throw ShelfError("unexpected fixture command")
            }
        }
    }
}
