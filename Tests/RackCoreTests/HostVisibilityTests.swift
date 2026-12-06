import Foundation
import os
import Testing
@testable import RackCore

@Test func hostVisibilityHidesBothScopesAndCustomPathsAndRestoresOnlyItsOwnBatch() throws {
    let f = try Fixture(), vault = Vault(f.layout)
    let old = try f.plugin("Previously disabled.vst3")
    let oldBatch = try vault.stage([Candidate(old.path)])
    let extra = f.root.appendingPathComponent("DAW custom")
    var files: [URL] = []
    for format in Format.allCases {
        for user in [true, false] {
            files.append(try f.plugin("Twin." + format.suffix, at: f.layout.root(format, user: user).appendingPathComponent("Maker")))
        }
    }
    let custom = try f.plugin("External.VST3", at: extra.appendingPathComponent("Nested"))
    files.append(custom)
    let link = extra.appendingPathComponent("Link.clap")
    try f.fm.createSymbolicLink(at: link, withDestinationURL: custom)
    files.append(link)
    let protected = try f.plugin("Protected.component", at: f.layout.root(.au, user: true))
    let inner = try f.plugin("Private.clap", at: extra.appendingPathComponent("Instrument.app/Contents"))
    let preset = extra.appendingPathComponent("Session.preset")
    try Data("preserve me".utf8).write(to: preset)
    let before = try files.map { try Identity.read($0.path) }
    let roots = [extra.path, custom.deletingLastPathComponent().path]
    let plan = try vault.hostPreview(customRoots: roots, protected: [protected.path])
    #expect(Set(plan.files.map(\.path)) == Set(files.map(\.path)))
    #expect(plan.notices.contains { $0.contains(protected.path) })
    let hidden = try vault.hideFromHosts(plan, expectedSession: nil, protected: [protected.path])
    #expect(hidden.hostRecoveryCount == files.count)
    #expect(files.allSatisfy { (try? Identity.read($0.path)) == nil })
    #expect([protected, inner, preset].allSatisfy { f.fm.fileExists(atPath: $0.path) })
    #expect(try vault.hostPreview(customRoots: roots, protected: [protected.path]).count == 0)
    #expect(throws: (any Error).self) { try vault.finish(hidden.id, entries: Set(hidden.entries.map(\.id)), trash: true) }
    let reopened = Vault(f.layout)
    #expect(try reopened.history().first { $0.hostRecoveryCount > 0 }?.id == hidden.id)
    let restored = try reopened.restoreHostVisibility(hidden.id)
    #expect(restored.hostRecoveryCount == 0)
    #expect(try files.map { try Identity.read($0.path) } == before)
    #expect(try reopened.history().first { $0.id == oldBatch.id }?.entries.first?.state == .stored)
    #expect(!f.fm.fileExists(atPath: old.path))
}

@Test func hostVisibilityRetriesInOneSessionAndKeepsReinstallCollisions() throws {
    let f = try Fixture(), v = Vault(f.layout)
    let a = try f.plugin(), b = try f.plugin("Another.vst3")
    let plan = try v.hostPreview(customRoots: [], protected: [])
    let originalB = f.root.appendingPathComponent("original")
    try f.fm.moveItem(at: b, to: originalB)
    _ = try f.plugin("Another.vst3")
    let first = try v.hideFromHosts(plan, expectedSession: nil)
    #expect(first.hostRecoveryCount == 1)
    #expect(first.entries.contains { $0.original == b.path && $0.state == .failed })
    let retryPlan = try v.hostPreview(customRoots: [], protected: [])
    #expect(throws: (any Error).self) { try v.hideFromHosts(retryPlan, expectedSession: nil) }
    let second = try v.hideFromHosts(retryPlan, expectedSession: first.id)
    #expect(second.id == first.id && second.hostRecoveryCount == 2)
    let beforeA = try #require(first.entries.first { $0.original == a.path }).identity
    _ = try f.plugin()
    let replacement = try Identity.read(a.path)
    let conflict = try Vault(f.layout).restoreHostVisibility(first.id)
    #expect(conflict.hostRecoveryCount == 1)
    #expect(try Identity.read(a.path) == replacement)
    #expect(f.fm.fileExists(atPath: b.path))
    try f.fm.moveItem(at: a, to: f.root.appendingPathComponent("new version"))
    #expect(try v.restoreHostVisibility(first.id).hostRecoveryCount == 0)
    #expect(try Identity.read(a.path) == beforeA)
}

@Test func hostVisibilityPreservesAudioExtensionElectionsAndReportsHostRegistration() throws {
    let f = try Fixture()
    let elections = OSAllocatedUnfairLock(initialState: ["One": HostElection.automatic, "Two": .use, "Off": .ignore, "Keep": .use])
    let registry = HostExtensionRegistry(list: {
        (elections.withLock { states in states.map { HostAudioExtension(id: $0.key, path: "/Applications/" + $0.key + ".app/PlugIns/Unit.appex", point: "com.apple.AudioUnit", election: $0.value) } }, [])
    }, set: { unit, election in elections.withLock { $0[unit.id] = election } }, stillEnumerated: { $0.id == "Two" })
    let vault = Vault(f.layout, registry: registry) { _ in throw ShelfError("Unexpected authorization") }
    let plan = try vault.hostPreview(customRoots: [], protected: ["/Applications/Keep.app"])
    #expect(Set(plan.extensions.map(\.id)) == ["One", "Two"])
    let hidden = try vault.hideFromHosts(plan, expectedSession: nil)
    #expect(hidden.hostRecoveryCount == 2 && hidden.entries.isEmpty)
    #expect(elections.withLock { $0["One"] == .ignore && $0["Two"] == .ignore && $0["Keep"] == .use })
    #expect(vault.hostRegistrationNotices(in: hidden).first?.contains("Two.app") == true)
    #expect(try vault.history().first?.hostRecoveryCount == 2)
    #expect(try vault.restoreHostVisibility(hidden.id).hostRecoveryCount == 0)
    #expect(elections.withLock { $0 == ["One": .automatic, "Two": .use, "Off": .ignore, "Keep": .use] })
    let preview = try vault.hostPreview(customRoots: [], protected: ["/Applications/Keep.app"])
    elections.withLock { $0["One"] = .ignore }
    let raced = try vault.hideFromHosts(preview, expectedSession: nil)
    #expect(raced.hostRecoveryCount == 1)
    _ = try vault.restoreHostVisibility(raced.id)
    #expect(elections.withLock { $0["One"] == .ignore && $0["Two"] == .use })
}

@Test func hostVisibilityParsesOnlyVerifiedAudioExtensionsAndRejectsInvalidRoots() throws {
    let f = try Fixture()
    let unit = f.root.appendingPathComponent("Space Unit.appex")
    let contents = unit.appendingPathComponent("Contents")
    try f.fm.createDirectory(at: contents, withIntermediateDirectories: true)
    let plist: [String: Any] = ["CFBundleIdentifier": "test.shelf.unit", "NSExtension": ["NSExtensionPointIdentifier": "com.apple.AudioUnit"]]
    try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0).write(to: contents.appendingPathComponent("Info.plist"))
    let cache = "aufx TEST Demo  -  Example   (file:///Library/Audio/One%20(Two).component/) [AUv2]\naugn sys1 appl"
    #expect(HostExtensionRegistry.registeredAUFiles(in: cache) == ["/Library/Audio/One (Two).component"])
    let line = "test.shelf.unit(1.0)\tUUID\tdate\t" + unit.path
    for (mark, election) in [("+", HostElection.use), ("-", .ignore), (" ", .automatic)] {
        let list = HostExtensionRegistry.parse(mark + "    " + line + "\n (1 plug-in)", point: "com.apple.AudioUnit")
        #expect(list.units.first?.election == election && list.notices.isEmpty)
    }
    #expect(HostExtensionRegistry.parse(line, point: "com.apple.AudioUnit-UI").units.isEmpty)
    #expect(HostExtensionRegistry.parse(line.replacingOccurrences(of: unit.path, with: "/System/Library/Test.appex"), point: "com.apple.AudioUnit").units.isEmpty)
    for path in ["/", "/System/Library", f.root.path, f.layout.store.path, contents.path] {
        #expect(throws: (any Error).self) { try f.layout.validateHostFolder(path) }
    }
    let missing = f.root.appendingPathComponent("Offline").path
    let plan = try Vault(f.layout).hostPreview(customRoots: [missing], protected: [])
    #expect(plan.count == 0 && plan.notices.contains { $0.contains(missing) })
}

private func hostTool(_ tool: String, _ arguments: [String]) throws -> String {
    let process = Process(), pipe = Pipe()
    process.executableURL = URL(fileURLWithPath: tool)
    process.arguments = arguments
    process.standardOutput = pipe
    process.standardError = pipe
    try process.run()
    let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    process.waitUntilExit()
    guard process.terminationStatus == 0 else { throw ShelfError(tool + " · " + String(output.suffix(700))) }
    return output
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["PLUGIN_SHELF_TEST_HOST_VOLUME"] == "1"))
func hostVisibilityExternalVolumeCanDisconnectAndRestoreInPlace() throws {
    let f = try Fixture(), vault = Vault(f.layout)
    let image = f.root.appendingPathComponent("External.dmg").path
    let mount = f.root.appendingPathComponent("Mount")
    try f.fm.createDirectory(at: mount, withIntermediateDirectories: true)
    _ = try hostTool("/usr/bin/hdiutil", ["create", "-quiet", "-size", "16m", "-fs", "HFS+", "-volname", "ShelfFixture", image])
    func attach() throws { _ = try hostTool("/usr/bin/hdiutil", ["attach", "-quiet", "-nobrowse", "-mountpoint", mount.path, image]) }
    func detach() throws { _ = try hostTool("/usr/bin/hdiutil", ["detach", "-quiet", mount.path]) }
    try attach()
    defer { try? detach() }
    let local = try f.plugin(), external = try f.plugin("External.clap", at: mount)
    let identity = try Identity.read(external.path)
    let batch = try vault.hideFromHosts(vault.hostPreview(customRoots: [mount.path], protected: []), expectedSession: nil)
    let entry = try #require(batch.entries.first { $0.original == external.path })
    let holding = vault.payload(batch.id, entry)
    #expect(holding.pathExtension == "disabled" && holding.lastPathComponent.hasPrefix("."))
    #expect(try Identity.read(holding.path).sameObject(identity))
    try detach()
    let partial = try Vault(f.layout).restoreHostVisibility(batch.id)
    #expect(partial.hostRecoveryCount == 1 && f.fm.fileExists(atPath: local.path))
    try attach()
    #expect(try Vault(f.layout).restoreHostVisibility(batch.id).hostRecoveryCount == 0)
    #expect(try Identity.read(external.path).inode == identity.inode)
}

// This probe is created only on a disposable GitHub runner. Only its unique absolute path
// is passed to the vault, even if the machine image also contains third-party Audio Units.
@Test(.enabled(if: ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] == "true" &&
                   ProcessInfo.processInfo.environment["PLUGIN_SHELF_TEST_HOST_AU"] == "1"))
func hostVisibilityCoreAudioRegistrarSeesInstalledHiddenAndRestoredAU() throws {
    let f = try Fixture()
    let systemRoot = Layout().root(.au, user: true)
    let name = "PluginShelfProbe" + UUID().uuidString.replacingOccurrences(of: "-", with: "")
    let bundle = systemRoot.appendingPathComponent(name + ".component")
    let binary = bundle.appendingPathComponent("Contents/MacOS/Probe")
    let source = f.root.appendingPathComponent("Probe.c")
    let built = f.root.appendingPathComponent(name + ".component")
    try f.fm.createDirectory(at: built.appendingPathComponent("Contents/MacOS"), withIntermediateDirectories: true)
    try Data("void *PluginShelfFactory(const void *description) { return (void *)0; }\n".utf8).write(to: source)
    _ = try hostTool("/usr/bin/xcrun", ["clang", "-bundle", source.path, "-o", built.appendingPathComponent("Contents/MacOS/Probe").path])
    let info: [String: Any] = ["CFBundleIdentifier": "test.pluginshelf." + name, "CFBundleName": name, "CFBundleExecutable": "Probe",
        "CFBundlePackageType": "BNDL", "CFBundleVersion": "1", "CFBundleShortVersionString": "1.0",
        "AudioComponents": [["name": "PluginShelf: " + name, "type": "aufx", "subtype": "shP0", "manufacturer": "PsHx",
                             "version": 65536, "factoryFunction": "PluginShelfFactory", "sandboxSafe": true]]]
    try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: built.appendingPathComponent("Contents/Info.plist"))
    _ = try hostTool("/usr/bin/codesign", ["--force", "--sign", "-", built.path])
    try f.fm.createDirectory(at: systemRoot, withIntermediateDirectories: true)
    try f.fm.moveItem(at: built, to: bundle)
    defer { try? f.fm.removeItem(at: bundle) }
    func verify(_ expected: Bool) throws {
        let deadline = Date().addingTimeInterval(30)
        repeat {
            let listing = try hostTool("/usr/bin/auval", ["-l"])
            if listing.contains(name) == expected { return }
            Thread.sleep(forTimeInterval: 0.5)
        } while Date() < deadline
        throw ShelfError("Apple auval -l did not report the expected presence " + String(expected))
    }
    try verify(true)
    let vault = Vault(f.layout)
    var plan = HostVisibilityPlan(roots: [systemRoot.path])
    plan.files = [try Candidate(bundle.path)]
    let hidden = try vault.hideFromHosts(plan, expectedSession: nil)
    try #require(hidden.hostRecoveryCount == 1 && !f.fm.fileExists(atPath: binary.path))
    try verify(false)
    #expect(try Vault(f.layout).restoreHostVisibility(hidden.id).hostRecoveryCount == 0)
    try verify(true)
    print("Apple auval -l verified the same AUv2 fixture: discoverable, absent after hiding, discoverable after restoration.")
}

@Test func hostVisibilityFollowsStandardFolderLinkAndPreservesProtectionThroughAlias() throws {
    let f = try Fixture(), vault = Vault(f.layout)
    let target = f.root.appendingPathComponent("Redirect")
    let standard = f.layout.root(.vst3, user: false)
    let synth = try f.plugin("Synth.vst3", at: target), keep = try f.plugin("Keep.vst3", at: target)
    try f.fm.createDirectory(at: standard.deletingLastPathComponent(), withIntermediateDirectories: true)
    try f.fm.createSymbolicLink(at: standard, withDestinationURL: target)
    let protected = standard.appendingPathComponent(keep.lastPathComponent).path
    let plan = try vault.hostPreview(customRoots: [], protected: [protected])
    #expect(plan.files.map(\.path) == [synth.path] && plan.roots == [target.path])
    let batch = try vault.hideFromHosts(plan, expectedSession: nil)
    #expect(f.fm.fileExists(atPath: keep.path))
    #expect(try Identity.read(standard.path).isLink)
    #expect(try vault.restoreHostVisibility(batch.id).hostRecoveryCount == 0)
    #expect(f.fm.fileExists(atPath: synth.path))
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["PLUGIN_SHELF_LIVE_READ"] == "1"))
func hostVisibilityLivePreviewOnlyReadsInstalledPlugins() throws {
    let layout = Layout()
    let before = scan(layout)
    let preview = try Vault(layout).hostPreview(customRoots: [], protected: [])
    let after = scan(layout)
    #expect(before.plugins.map(\.path) == after.plugins.map(\.path))
    print("Read-only host preview: \(preview.files.count) plug-in files, \(preview.extensions.count) AUv3 extensions, \(preview.notices.count) notices.")
}
