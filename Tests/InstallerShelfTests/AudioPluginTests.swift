import Foundation
import InstallerShelfCore
import InstallerShelfWorkflow
import Testing

private func runTool(_ executable: String, _ arguments: [String], in directory: URL? = nil) throws {
    let tool = Process()
    tool.executableURL = URL(fileURLWithPath: executable)
    tool.arguments = arguments
    tool.currentDirectoryURL = directory
    tool.standardOutput = FileHandle.nullDevice
    try tool.run()
    tool.waitUntilExit()
    try #require(tool.terminationStatus == 0)
}

private func buildPackage(_ fixture: ShelfFixture, name: String, files: [String], location: String = "/") throws -> URL {
    let root = fixture.base.appendingPathComponent(UUID().uuidString)
    for file in files {
        let url = root.appendingPathComponent(file)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("test fixture".utf8).write(to: url)
    }
    let output = fixture.downloads.appendingPathComponent(name)
    try runTool("/usr/bin/pkgbuild", ["--root", root.path, "--identifier", "test.installershelf." + UUID().uuidString,
                                     "--version", "1", "--install-location", location, output.path])
    return output
}

private func inspect(_ fixture: ShelfFixture, _ name: String, diskImage: Bool = false) async throws -> AudioPluginInspection {
    let snapshot = try await fixture.store.snapshot()
    let item = try #require(snapshot.downloads.first { $0.name == name })
    return await AudioPluginInspector().inspect(item, at: fixture.downloads.appendingPathComponent(name), includingDiskImage: diskImage)
}

private func plist(_ values: [String: Any]) throws -> String {
    let data = try PropertyListSerialization.data(fromPropertyList: values, format: .xml, options: 0)
    return try #require(String(data: data, encoding: .utf8))
}

@Test func identifiesRenamedComponentAndDistributionPackagesByPayloadAndNestedZIP() async throws {
    let f = try ShelfFixture()
    let component = try buildPackage(f, name: "Edition 4.pkg", files: [
        "Library/Audio/Plug-Ins/VST3/Delay.vst3/Contents/MacOS/Delay",
        "Library/Application Support/Avid/Audio/Plug-Ins/Delay.aaxplugin/Contents/MacOS/Delay"])
    let distribution = f.downloads.appendingPathComponent("Bundle.pkg")
    try runTool("/usr/bin/productbuild", ["--package", component.path, distribution.path])
    try runTool("/usr/bin/zip", ["-q", f.downloads.appendingPathComponent("Delivery.zip").path, component.lastPathComponent], in: f.downloads)
    for name in ["Edition 4.pkg", "Bundle.pkg", "Delivery.zip"] {
        let result = try await inspect(f, name)
        #expect(result.verdict == .confirmed && result.formats == ["AAX", "VST3"])
        #expect(result.evidence.contains(where: { $0.contains("Delay.vst3") }))
    }
    let unit = try buildPackage(f, name: "Unit.pkg", files: ["Echo.component/Contents/MacOS/Echo"],
                         location: "/Library/Audio/Plug-Ins/Components")
    #expect(try await inspect(f, "Unit.pkg").formats == ["AU"])
    let product = f.downloads.appendingPathComponent("Unit Suite.pkg")
    try runTool("/usr/bin/productbuild", ["--package", unit.path, product.path])
    #expect(try await inspect(f, "Unit Suite.pkg").formats == ["AU"])
    let suite = f.downloads.appendingPathComponent("Complete.pkg")
    try runTool("/usr/bin/productbuild", ["--package", component.path, "--package", unit.path, suite.path])
    let complete = try await inspect(f, "Complete.pkg")
    #expect(complete.formats == ["AAX", "AU", "VST3"], "组件包判断依据为 \(complete.evidence)")
    _ = try buildPackage(f, name: "Target.pkg", files: ["Contents/MacOS/Echo"],
                         location: "/Library/Audio/Plug-Ins/VST3/Echo.vst3")
    #expect(try await inspect(f, "Target.pkg").formats == ["VST3"])
    _ = try buildPackage(f, name: "Audio Editor.pkg", files: ["Applications/Editor.app/Contents/MacOS/Editor", "Media/Loop.wav"])
    #expect(try await inspect(f, "Audio Editor.pkg").verdict == .notFound)
}

@Test func archiveAndBundleMetadataSeparatesAudioExtensionsFromOtherPlugInsAndSamples() async throws {
    let f = try ShelfFixture()
    let unit = try plist(["NSExtension": ["NSExtensionPointIdentifier": "com.apple.AudioUnit-UI"]])
    let camera = try plist(["CFBundleIdentifier": "test.video.component"])
    let otherExtension = try plist(["NSExtension": ["NSExtensionPointIdentifier": "com.apple.share-services"]])
    let formats = ["Mac/Keys.vst/Contents/MacOS/Keys": "bin", "Mac/Grain.clap/Contents/Info.plist": "plist",
                   "Mac/Echo.dpm/Contents/MacOS/Echo": "bin", "App.app/Contents/PlugIns/Synth.appex/Contents/Info.plist": unit]
    try f.zip("Collection.zip", entries: formats)
    try f.sevenZip("Collection.7z", entries: formats)
    for name in ["Collection.zip", "Collection.7z"] {
        let result = try await inspect(f, name)
        #expect(result.verdict == .confirmed && result.formats == ["AUv3", "CLAP", "RTAS", "VST2"])
    }
    try f.file("Recorder.app/Contents/PlugIns/Synth.appex/Contents/Info.plist", contents: unit)
    #expect(try await inspect(f, "Recorder.app").formats == ["AUv3"])
    try f.file("Player.app/Contents/PlugIns/Share.appex/Contents/Info.plist", contents: otherExtension)
    try f.file("Player.app/Contents/Camera.component/Contents/Info.plist", contents: camera)
    #expect(try await inspect(f, "Player.app").verdict == .notFound)
    let au = try plist(["AudioComponents": [["type": "aufx", "name": "Chorus"]]])
    try f.zip("Chorus.zip", entries: ["Chorus.component/Contents/Info.plist": au])
    #expect(try await inspect(f, "Chorus.zip").formats == ["AU"])
    try f.zip("VST3 Samples.zip", entries: ["VST3/Loop.wav": "sample", "Guide.vst3.pdf": "manual", "Fake.vst3/Contents/Readme.txt": "note",
              "__MACOSX/Fake.vst3/Contents/MacOS/Fake": "metadata"],
              links: ["Fake.vst3/Contents/Info.plist": "Guide.vst3.pdf"])
    #expect(try await inspect(f, "VST3 Samples.zip").verdict == .notFound)
    try f.rar("Notes.rar", contents: .ordinary)
    #expect(try await inspect(f, "Notes.rar").verdict == .notFound)
    try f.rar("Split.rar", contents: .volume)
    #expect(try await inspect(f, "Split.rar").verdict == .unknown)
}

@Test func unreadableOpaqueAndReplacedFilesNeverConfirmAudioFromNames() async throws {
    let f = try ShelfFixture()
    try f.file("VST3 and AAX.pkg", contents: "invalid")
    let suspect = try await inspect(f, "VST3 and AAX.pkg")
    #expect(suspect.verdict == .possible && suspect.formats == ["AAX", "VST3"])
    try f.file("Vendor.pkg", contents: "invalid")
    #expect(try await inspect(f, "Vendor.pkg").verdict == .unknown)
    try f.zip("Opaque.zip", entries: ["Setup.dmg": "nested image"])
    #expect(try await inspect(f, "Opaque.zip").verdict == .unknown)
    let before = try await f.store.snapshot()
    let stale = try #require(before.downloads.first { $0.name == "Vendor.pkg" })
    let replacement = try f.file("Vendor.pkg", contents: "different revision")
    let result = await AudioPluginInspector().inspect(stale, at: replacement)
    #expect(result.verdict == .unknown && result.evidence.contains(where: { $0.contains("已变化") }))
}

@Test func inspectsOnlyRequestedDiskImagesAndDetachesOwnVolume() async throws {
    let f = try ShelfFixture()
    let contents = f.base.appendingPathComponent("ImageContents")
    try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
    let package = try buildPackage(f, name: "Setup.pkg", files: ["Echo.vst3/Contents/MacOS/Echo"])
    try FileManager.default.moveItem(at: package, to: contents.appendingPathComponent("Setup.pkg"))
    let volume = "ShelfTest-" + UUID().uuidString.prefix(12)
    let image = f.downloads.appendingPathComponent("Tools.dmg")
    try runTool("/usr/bin/hdiutil", ["create", "-quiet", "-format", "UDZO", "-fs", "HFS+", "-volname", String(volume),
                                    "-srcfolder", contents.path, image.path])
    #expect(try await inspect(f, "Tools.dmg").verdict == .unknown)
    let result = try await inspect(f, "Tools.dmg", diskImage: true)
    #expect(result.verdict == .confirmed && result.formats == ["VST3"])
    try runTool("/usr/bin/zip", ["-q", f.downloads.appendingPathComponent("Delivery.zip").path, image.lastPathComponent], in: f.downloads)
    let unopened = try await inspect(f, "Delivery.zip")
    #expect(unopened.verdict == .unknown && unopened.hasEmbeddedDiskImage)
    #expect(try await inspect(f, "Delivery.zip", diskImage: true).formats == ["VST3"])
    let tool = Process()
    tool.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
    tool.arguments = ["info", "-plist"]
    let pipe = Pipe()
    tool.standardOutput = pipe
    try tool.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    tool.waitUntilExit()
    let info = try #require(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
    let images = try #require(info["images"] as? [[String: Any]])
    #expect(images.allSatisfy { ($0["image-path"] as? String).map { URL(fileURLWithPath: $0).resolvingSymlinksInPath() != image.resolvingSymlinksInPath() } ?? true })
}

@MainActor @Test func refreshedWorkspaceReclassifiesReplacementsAndFiledItems() async throws {
    let f = try ShelfFixture()
    let file = try f.zip("Delivery.zip", entries: ["Echo.vst3/Contents/MacOS/Echo": "fixture"])
    let model = ShelfModel(store: f.store)
    #expect(await model.readSnapshot())
    let original = try #require(model.snapshot?.downloads.first)
    await model.checkAudio(original, on: .inbox)
    #expect(model.audioResult(original, on: .inbox).formats == ["VST3"])
    #expect(!model.isChecked(original))
    let filed = try await f.store.archive([original])
    #expect(filed.count == 1)
    try f.zip(file.lastPathComponent, entries: ["Samples/Loop.wav": "sample"])
    #expect(await model.readSnapshot())
    let replacement = try #require(model.snapshot?.downloads.first)
    let archived = try #require(model.snapshot?.archived.first)
    await model.checkAudio(replacement, on: .inbox)
    await model.checkAudio(archived, on: .archive)
    #expect(model.audioResult(replacement, on: .inbox).verdict == .notFound)
    #expect(model.audioResult(archived, on: .archive).verdict == .confirmed)
}

@MainActor @Test func dragInstallPlugInsAreVisibleAndKeepTheirArchiveOptIn() async throws {
    let f = try ShelfFixture()
    try f.file("Loose.vst3/Contents/MacOS/Loose")
    try f.file("Collection/Space.clap/Contents/Info.plist")
    try f.file("Suite/Keys.vst3/Contents/MacOS/Keys")
    try f.file("Suite/Setup.pkg")
    try f.file("Manual.vst3/Contents/Readme.txt")
    try f.file("Video.component/Contents/Info.plist", contents: try plist(["CFBundleIdentifier": "test.video"]))
    try f.file("Gain.component/Contents/Info.plist", contents: try plist(["AudioComponents": [["type": "aufx"]]]))
    let model = ShelfModel(store: f.store)
    try #require(await model.readSnapshot())
    model.scope = .review
    #expect(Set(model.visibleItems.map(\.name)) == ["Loose.vst3", "Collection", "Gain.component"])
    #expect(model.checkedItems.isEmpty)
    for (name, format) in [("Loose.vst3", "VST3"), ("Collection", "CLAP"), ("Gain.component", "AU")] {
        let item = try #require(model.visibleItems.first { $0.name == name })
        await model.checkAudio(item, on: .inbox)
        #expect(model.audioResult(item, on: .inbox).formats == [format])
    }
    model.scope = .ready
    #expect(model.checkedItems.map(\.name) == ["Suite"])
}
