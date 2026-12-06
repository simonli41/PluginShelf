import Foundation
import InstallerShelfCore
import InstallerShelfWorkflow
import Testing

@MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["PLUGIN_SHELF_PERFORMANCE"] == "1"))
func performanceRecognitionWithPackageAndZIPPayloads() async throws {
    let files = FileManager.default
    let directory = files.temporaryDirectory.appendingPathComponent("shelf-payload-benchmark-" + UUID().uuidString)
        .resolvingSymlinksInPath()
    try files.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? files.removeItem(at: directory) }
    let downloads = directory.appendingPathComponent("Downloads")
    try files.createDirectory(at: downloads, withIntermediateDirectories: false)
    let fixture = Task.detached {
        func run(_ executable: String, _ arguments: [String], in directory: URL) throws {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = arguments
            process.currentDirectoryURL = directory
            process.standardOutput = FileHandle.nullDevice
            try process.run()
            process.waitUntilExit()
            try #require(process.terminationStatus == 0)
        }

        func package(_ title: String, file: String) throws -> URL {
            let root = directory.appendingPathComponent(title)
            let document = root.appendingPathComponent(file)
            try files.createDirectory(at: document.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("Synthetic read-only benchmark fixture".utf8).write(to: document)
            let output = directory.appendingPathComponent(title + ".pkg")
            try run("/usr/bin/pkgbuild", ["--root", root.path, "--identifier", "test.shelf." + title,
                                         "--version", "1.0", "--install-location", "/", output.path], in: directory)
            return output
        }
        let audio = try package("Audio", file: "Library/Audio/Plug-Ins/VST3/Delay.vst3/Contents/MacOS/Delay")
        let ordinary = try package("Ordinary", file: "Applications/Editor.app/Contents/MacOS/Editor")
        let zipped = directory.appendingPathComponent("Delivery.zip")
        try run("/usr/bin/zip", ["-q", zipped.path, audio.lastPathComponent], in: directory)
        for index in 0..<12 {
            try files.copyItem(at: audio, to: downloads.appendingPathComponent("Edition \(index).pkg"))
            try files.copyItem(at: ordinary, to: downloads.appendingPathComponent("Editor \(index).pkg"))
            try files.copyItem(at: zipped, to: downloads.appendingPathComponent("Delivery \(index).zip"))
        }
    }
    try await fixture.value

    var readings: [UInt64] = []
    for index in 0..<6 {
        let store = ShelfStore(locations: ShelfLocations(downloads: downloads, stateDirectory: directory.appendingPathComponent("State")))
        let model = ShelfModel(store: store)
        let start = DispatchTime.now().uptimeNanoseconds
        model.startPluginRecognition()
        let report = try #require(model.recognitionReport)
        let deadline = ContinuousClock.now + .seconds(35)
        while report.isRunning && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(5)) }
        try #require(report.phase == .complete)
        #expect(report.completed == 36 && report.groups[.confirmed]?.count == 24 && report.groups[.notFound]?.count == 12)
        #expect(report.groups[.confirmed]?.allSatisfy { $0.inspection.formats == ["VST3"] } == true)
        if index > 0 { readings.append(DispatchTime.now().uptimeNanoseconds - start) }
    }
    print("SHELF_PERF\trecognition.pkg-zip.36\t180\t" + readings.map(String.init).joined(separator: ","))
}
