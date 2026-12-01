import Foundation
import InstallerShelfCore
import Testing

@Test func recognizesInstallersInsideRARAndSevenZip() async throws {
    let fixture = try ShelfFixture()
    try fixture.rar("Legacy.rar", contents: .legacyInstaller)
    try fixture.rar("Modern.RAR", contents: .modernInstaller)
    try fixture.rar("Photos.rar", contents: .ordinary)
    try fixture.rar("Split.part1.rar", contents: .volume)
    try fixture.sevenZip("Portable.7z", entries: ["Release/Build/Recorder.app/Contents/Info.plist": "plist"])
    try fixture.sevenZip("Notes.7z", entries: ["Notes.txt": "notes", "__MACOSX/Setup.pkg": "metadata"],
                         links: ["Shortcut.pkg": "Notes.txt"])
    try fixture.sevenZip("Package Folder/Payload.7z", entries: ["使用说明.txt": "readme", "安装.pkg": "installer"])
    try fixture.rar("RAR Folder/Payload.rar", contents: .legacyInstaller)
    try fixture.sevenZip("Incomplete.7z", entries: ["Setup.pkg": "installer"])
    try fixture.file("Incomplete.7z.crdownload")
    try fixture.file("Unreadable.7z", contents: "Not an archive")

    let snapshot = try await fixture.store.snapshot()
    let items = Dictionary(uniqueKeysWithValues: snapshot.downloads.map { ($0.name, $0) })
    #expect(items["Legacy.rar"]?.reason == .containsInstaller("Legacy.pkg", needsReview: false))
    #expect(items["Modern.RAR"]?.reason == .containsInstaller("版本/macOS/Release/安装器.pkg", needsReview: false))
    #expect(items["Portable.7z"]?.reason == .containsInstaller("Release/Build/Recorder.app", needsReview: false))
    #expect(items["Portable.7z"]?.format == "7z")
    #expect(items["Package Folder"]?.reason == .containsInstaller("Payload.7z › 安装.pkg", needsReview: false))
    #expect(items["RAR Folder"]?.reason == .containsInstaller("Payload.rar › Legacy.pkg", needsReview: false))
    #expect(items["Photos.rar"]?.reason == .reviewArchive)
    #expect(items["Split.part1.rar"]?.reason == .reviewArchive)
    #expect(items["Notes.7z"]?.reason == .reviewArchive)
    #expect(items["Unreadable.7z"]?.reason == .reviewArchive)
    #expect(items["Incomplete.7z"] == nil && snapshot.pendingDownloads == 1)
}

@Test func archivingAndRestoringKeepsOriginalRARAndSevenZipBytes() async throws {
    let fixture = try ShelfFixture()
    let rar = try fixture.rar("Studio.rar", contents: .modernInstaller)
    let sevenZip = try fixture.sevenZip("Panel.7z", entries: ["Install/Panel.dmg": "fixture", "Readme.txt": "readme"])
    let files = [rar, sevenZip]
    let originals = try files.map { try Data(contentsOf: $0) }
    let snapshot = try await fixture.store.snapshot()
    let chosen = snapshot.downloads.filter { !$0.needsReview }

    let report = try await fixture.store.archive(chosen)
    let batch = try #require(report.batchID)
    #expect(report.count == 2 && report.issues.isEmpty)
    let names = try FileManager.default.contentsOfDirectory(atPath: fixture.locations.archive.path)
    #expect(Set(names) == ["Studio.rar", "Panel.7z"])
    for (file, bytes) in zip(files, originals) {
        #expect(try Data(contentsOf: fixture.locations.archive.appendingPathComponent(file.lastPathComponent)) == bytes)
    }

    let undone = try await fixture.store.restore(batchID: batch)
    #expect(undone.count == 2 && undone.issues.isEmpty)
    for (file, bytes) in zip(files, originals) {
        #expect(try Data(contentsOf: file) == bytes)
    }
}

// Minimal stored RAR4 and RAR5 archives containing only harmless test data.
enum RARFixture: String {
    case legacyInstaller = "UmFyIRoHAM+QcwAADQAAAAAAAAD4qHQAgCoACQAAAAkAAAADSb91rAAAIQAUMAoApIEAAExlZ2FjeS5wa2dpbnN0YWxsZXIEsHsAAAcA"
    case modernInstaller = "UmFyIRoHAQDFGjMyAwEAAKJ0T4kxAgIJBAmkgwJJv3WsAAEi54mI5pysL21hY09TL1JlbGVhc2Uv5a6J6KOF5ZmoLnBrZ2luc3RhbGxlchmyOjUDBQAA"
    case ordinary = "UmFyIRoHAQDFGjMyAwEAAMJzn6MfAgIFBAWkgwKMphsBAAEQUGhvdG9zL05vdGVzLnR4dG5vdGVzGbI6NQMFAAA="
    case volume = "UmFyIRoHAQBTKjRFAwEAAXY/Jf8YAgIJBAmkgwJJv3WsAAEJU2V0dXAucGtnaW5zdGFsbGVyGbI6NQMFAAA="
}

extension ShelfFixture {
    @discardableResult
    func rar(_ name: String, contents: RARFixture) throws -> URL {
        let data = try #require(Data(base64Encoded: contents.rawValue))
        let file = downloads.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: file)
        return file
    }
}
