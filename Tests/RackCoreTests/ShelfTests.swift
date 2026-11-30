import Foundation
import Testing
@testable import RackCore

private final class Fixture {
    let fm = FileManager.default
    let root: URL
    let layout: Layout
    init() throws {
        let physical = try #require(realpath(FileManager.default.temporaryDirectory.path, nil))
        defer { free(physical) }
        root = URL(fileURLWithPath: String(cString: physical)).appendingPathComponent("shelf-" + UUID().uuidString)
        layout = Layout(user: root.appendingPathComponent("UserLibrary"), system: root.appendingPathComponent("Library"),
            applications: root.appendingPathComponent("Applications"), store: root.appendingPathComponent("State"))
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
    }
    deinit { try? fm.removeItem(at: root) }
    func plugin(_ name: String = "Echo.vst3", at parent: URL? = nil) throws -> URL {
        let url = (parent ?? layout.root(.vst3, user: true)).appendingPathComponent(name)
        let contents = url.appendingPathComponent("Contents")
        try fm.createDirectory(at: contents.appendingPathComponent("MacOS"), withIntermediateDirectories: true)
        let info = ["CFBundleIdentifier": "test.echo", "CFBundleExecutable": "Echo", "CFBundleShortVersionString": "1.2"]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: contents.appendingPathComponent("Info.plist"))
        let exe = contents.appendingPathComponent("MacOS/Echo")
        try Data("fixture".utf8).write(to: exe)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: exe.path)
        return url
    }
}

@Test func sixFormatsScopesNestedFoldersAndBundleBoundaries() throws {
    let f = try Fixture()
    for format in Format.allCases {
        for user in [true, false] {
            let base = f.layout.root(format, user: user).appendingPathComponent("Maker")
            let bundle = try f.plugin("Delay." + format.suffix, at: base)
            _ = try f.plugin("Inner." + format.suffix, at: bundle)
        }
    }
    let actual = scan(f.layout)
    #expect(actual.warnings.isEmpty)
    #expect(actual.plugins.count == 12)
    #expect(actual.plugins.allSatisfy { $0.name == "Delay" && $0.version == "1.2" })
}

@Test func reversibleBatchAndReinstallCollision() throws {
    let f = try Fixture(), p = try f.plugin(), vault = Vault(f.layout)
    let batch = try vault.stage([Candidate(p.path)])
    let ids = Set(batch.entries.map(\.id))
    #expect(batch.entries[0].state == .stored)
    #expect(scan(f.layout).plugins.isEmpty)
    _ = try f.plugin()
    let conflict = try vault.finish(batch.id, entries: ids, trash: false)
    #expect(conflict.entries[0].state == .stored)
    #expect(!conflict.entries[0].note.isEmpty)
    try f.fm.removeItem(at: p)
    let restored = try vault.finish(batch.id, entries: ids, trash: false)
    #expect(restored.entries[0].state == .restored)
    #expect(scan(f.layout).plugins.count == 1)
    #expect(try vault.history().first?.entries.first?.state == .restored)
}

@Test func crashBetweenMoveAndJournalUpdate() throws {
    let f = try Fixture(), p = try f.plugin(), v = Vault(f.layout)
    var batch = try v.stage([Candidate(p.path)])
    batch.entries[0].state = .planned
    let manifest = f.layout.store.appendingPathComponent("Batches/" + batch.id.uuidString + "/manifest.json")
    try JSONEncoder().encode(batch).write(to: manifest, options: .atomic)
    #expect(try v.history()[0].entries[0].state == .stored)
    _ = try v.finish(batch.id, entries: [batch.entries[0].id], trash: false)
    #expect(f.fm.fileExists(atPath: p.path))
}

@Test func sharedDescendantRejectsWholeBundleAndOtherItemsProceed() throws {
    let f = try Fixture(), shared = try f.plugin(), ok = try f.plugin("Solo.vst3")
    let batch = try Vault(f.layout).stage([Candidate(shared.path, receipt: "demo.pkg"), Candidate(ok.path, receipt: "demo.pkg")], owners: { path in
        if path == shared.appendingPathComponent("Contents/MacOS/Echo").path { return ["demo.pkg", "other.pkg"] }
        return ["demo.pkg"]
    })
    #expect(batch.entries.map(\.state) == [.failed, .stored])
    #expect(f.fm.fileExists(atPath: shared.path))
}

@Test func unknownOwnershipAndReplacedSourceStayPut() throws {
    let f = try Fixture(), p = try f.plugin(), v = Vault(f.layout)
    let unknown = try v.stage([Candidate(p.path, receipt: "audio.pkg")], owners: { _ in [] })
    #expect(unknown.entries[0].state == .failed)
    let old = try Candidate(p.path)
    try f.fm.moveItem(at: p, to: f.root.appendingPathComponent("old"))
    _ = try f.plugin()
    #expect(try v.stage([old]).entries[0].state == .failed)
    #expect(f.fm.fileExists(atPath: p.path))
}

@Test func symlinksAreMovedAsLinksAndSymlinkAncestorsBlocked() throws {
    let f = try Fixture(), target = try f.plugin("Outside.vst3", at: f.root)
    let dir = f.layout.root(.vst3, user: true)
    try f.fm.createDirectory(at: dir, withIntermediateDirectories: true)
    let link = dir.appendingPathComponent("Linked.vst3")
    try f.fm.createSymbolicLink(at: link, withDestinationURL: target)
    #expect(scan(f.layout).plugins.first?.link == true)
    let v = Vault(f.layout), b = try v.stage([Candidate(link.path)])
    #expect(b.entries[0].state == .stored)
    #expect(f.fm.fileExists(atPath: target.path))
    let indirect = dir.appendingPathComponent("Alias")
    try f.fm.createSymbolicLink(at: indirect, withDestinationURL: f.root)
    #expect(try v.stage([Candidate(indirect.appendingPathComponent("Outside.vst3").path)]).entries[0].state == .failed)
}

@Test func installPublishesOneCompleteBundleAndSnapshotTracksRemoval() throws {
    let f = try Fixture(), p = try f.plugin(at: f.root)
    let before = Snapshot(scan(f.layout).plugins)
    let copy = try installLocal(p, layout: f.layout)
    #expect(f.fm.fileExists(atPath: p.path))
    #expect(throws: (any Error).self) { try installLocal(p, layout: f.layout) }
    let after = Snapshot(scan(f.layout).plugins)
    #expect(after.changes(from: before) == ["＋ 新增  " + copy.path])
    #expect(before.changes(from: after) == ["− 移除  " + copy.path])
    #expect(after.changes(from: after).isEmpty)
}

@Test func receiptRelativePathsAndOutsideRoots() throws {
    #expect(try Receipts.paths(Data("My Plug.vst3\n".utf8), base: "/Library/Audio/Plug-Ins/VST3") == ["/Library/Audio/Plug-Ins/VST3/My Plug.vst3"])
    #expect(throws: (any Error).self) { try Receipts.paths(Data("../elsewhere".utf8), base: "/Library") }
    let f = try Fixture(), outsider = try f.plugin(at: f.root)
    #expect(throws: (any Error).self) { try Vault(f.layout).stage([Candidate(outsider.path)]) }
    #expect(f.fm.fileExists(atPath: outsider.path))
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["PLUGIN_SHELF_LIVE_READ"] == "1"))
func readRealCatalogAndReceipts() throws {
    let layout = Layout(), r = Receipts(), inv = scan(layout)
    let (receipts, warnings) = try r.discover(layout) { _, _ in }
    var checked = false
    for receipt in receipts {
        let details = try r.details(receipt, layout: layout)
        guard let c = details.candidates.first(where: { $0.role == .plugin }) else { continue }
        checked = try r.ownership(of: c.path).contains(receipt.id)
        if checked { break }
    }
    print("Live read: \(inv.plugins.count) plug-ins; \(receipts.count) audio receipts; \(inv.warnings.count + warnings.count) scan warnings; receipt ownership match: \(checked)")
    #expect(receipts.isEmpty || checked)
}

@Test func previewSizesAndSeparatesSharedItems() throws {
    let f = try Fixture(), keep = try f.plugin(), move = try f.plugin("Move.vst3")
    let result = try preview([Candidate(keep.path, receipt: "one"), Candidate(move.path)], owners: { _ in ["one", "two"] })
    #expect(result.ready.map(\.path) == [move.path])
    #expect(result.retained.count == 1)
    #expect(result.bytes > 0 && !result.partialSize)
    #expect(f.fm.fileExists(atPath: keep.path) && f.fm.fileExists(atPath: move.path))
}

@Test func emptyFolderAndExactPreferencesHaveNarrowBoundaries() throws {
    let f = try Fixture(), v = Vault(f.layout)
    let dir = f.layout.libraries[0].appendingPathComponent("Application Support/Fixture")
    let pref = f.layout.libraries[0].appendingPathComponent("Preferences/test.echo.plist")
    try f.fm.createDirectory(at: dir, withIntermediateDirectories: true)
    try f.fm.createDirectory(at: pref.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("pref".utf8).write(to: pref)
    let b = try v.stage([Candidate(dir.path, role: .emptyDirectory, receipt: "demo"), Candidate(pref.path, role: .preference, receipt: "demo")],
        owners: { $0 == pref.path ? [] : ["demo"] })
    #expect(b.entries.allSatisfy { $0.state == .stored })
    _ = try v.finish(b.id, entries: Set(b.entries.map(\.id)), trash: false)
    #expect(f.fm.fileExists(atPath: dir.path) && f.fm.fileExists(atPath: pref.path))
    #expect(!Receipts.validPreferenceID("com.apple.finder"))
    #expect(!Receipts.validPreferenceID("../test"))
    #expect(Receipts.insideForeignBundle("/Library/Application Support/Vendor/Manager.app/Contents/MacOS/app"))
}

@Test func inspectInstalledPackageAndGateReceiptRemoval() throws {
    let f = try Fixture(), p = try f.plugin(), id = "org.example.Echo"
    let base = f.layout.libraries[0]
    let pref = base.appendingPathComponent("Preferences/test.echo.plist")
    let support = base.appendingPathComponent("Application Support/Echo/factory.bin")
    for leaf in [pref, support] {
        try f.fm.createDirectory(at: leaf.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("content".utf8).write(to: leaf)
    }
    let receipts = Receipts(query: { args in
        let plist: Any
        switch args.first {
        case "--pkgs-plist": plist = [id, "com.apple.Example"]
        case "--pkg-info-plist": plist = ["volume": "/", "install-location": base.path, "pkg-version": "1.0"]
        case "--files": return Data("Audio/Plug-Ins/VST3/Echo.vst3/Contents/Info.plist\nApplication Support/Echo/factory.bin".utf8)
        case "--file-info-plist": plist = ["path": args[1], "path-info": [["pkgid": id]]]
        default: throw ShelfError("unexpected query")
        }
        return try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
    })
    let package = try #require(receipts.discover(f.layout) { _, _ in }.0.first)
    let details = try receipts.details(package, layout: f.layout)
    #expect(Set(details.candidates.map(\.path)) == [p.path, pref.path, support.path])
    #expect(throws: (any Error).self) { try receipts.checkForget(package, layout: f.layout) }
    let batch = try Vault(f.layout).stage([Candidate(p.path, receipt: id)], owners: { _ in [id] })
    #expect(throws: (any Error).self) { try receipts.checkForget(package, layout: f.layout) }
    _ = try Vault(f.layout).finish(batch.id, entries: [batch.entries[0].id], trash: false)
    try f.fm.removeItem(at: p)
    #expect(throws: (any Error).self) { try receipts.checkForget(package, layout: f.layout) }
    try f.fm.removeItem(at: support)
    try receipts.checkForget(package, layout: f.layout)
}

@Test func damagedManifestDoesNotHideHealthyHistory() throws {
    let f = try Fixture(), p = try f.plugin(), v = Vault(f.layout)
    let batch = try v.stage([Candidate(p.path)])
    let invalid = f.layout.store.appendingPathComponent("Batches/" + UUID().uuidString)
    try f.fm.createDirectory(at: invalid, withIntermediateDirectories: false)
    let (history, issues) = try v.readHistory()
    #expect(history.map(\.id) == [batch.id])
    #expect(issues.count == 1)
    #expect(throws: (any Error).self) { try v.history() }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["PLUGIN_SHELF_TEST_TRASH"] == "1"))
func systemTrashReceivesOnlyTheStagedFixture() throws {
    let f = try Fixture(), p = try f.plugin(UUID().uuidString + ".vst3"), v = Vault(f.layout)
    let identity = try Identity.read(p.path)
    let batch = try v.stage([Candidate(p.path)])
    let result = try v.finish(batch.id, entries: [batch.entries[0].id], trash: true)
    #expect(result.entries[0].state == .trashed)
    let dest = try #require(result.entries[0].trashPath)
    let moved = try Identity.read(dest)
    #expect(moved.sameObject(identity))
    if moved.sameObject(identity) { try f.fm.removeItem(atPath: dest) }
}
