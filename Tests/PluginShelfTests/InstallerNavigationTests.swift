import AppKit
import InstallerShelfCore
import InstallerShelfWorkflow
import SwiftUI
import Testing
import Vision
@testable import PluginShelf

@MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["PLUGIN_SHELF_NATIVE_UI"] == "1"))
func installerNavigationAndActionsInSameWindow() async throws {
    _ = NSApplication.shared
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let downloads = root.appendingPathComponent("Downloads")
    try fm.createDirectory(at: downloads, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }
    let file = downloads.appendingPathComponent("Keyboard Kit.pkg")
    try Data("fixture".utf8).write(to: file)
    let installers = ShelfModel(store: ShelfStore(locations: ShelfLocations(downloads: downloads, stateDirectory: root.appendingPathComponent("State"))))
    let suite = "test.PluginShelf.nativeNavigation." + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let plugins = Model(defaults: defaults)
    plugins.inventoryReady = true
    plugins.receiptReady = true
    let host = NSHostingView(rootView: MainView().environmentObject(plugins).environmentObject(installers)
        .defaultAppStorage(defaults).environment(\.locale, Locale(identifier: "zh_CN")))
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1190, height: 740),
                          styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = host
    window.makeKeyAndOrderFront(nil)
    defer { window.close() }
    try await Task.sleep(for: .milliseconds(350))
    #expect(installers.snapshot == nil)
    func views(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(views) }
    let tables = views(host).compactMap { $0 as? NSTableView }
    let sidebar = try #require(tables.first { $0.numberOfRows == 7 })
    let libraryRow = sidebar.selectedRow
    try #require(libraryRow >= 0)
    sidebar.selectRowIndexes(IndexSet(integer: libraryRow + 2), byExtendingSelection: false)
    try await Task.sleep(for: .milliseconds(450))
    #expect(plugins.page == .installers)
    #expect(installers.snapshot?.downloads.first?.name == file.lastPathComponent)
    // Locate the visible button on the rendered host, then send the click only to this fixture window.
    func press(suffix: String) throws {
        host.layoutSubtreeIfNeeded()
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let image = try #require(bitmap.cgImage)
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["zh-Hans", "en-US"]
        request.usesLanguageCorrection = false
        try VNImageRequestHandler(cgImage: image).perform([request])
        let labels = (request.results ?? []).compactMap { $0.topCandidates(1).first }
        let wanted = suffix.filter { !$0.isWhitespace }
        let label = try #require(labels.first { $0.string.filter { !$0.isWhitespace }.hasSuffix(wanted) },
                                 "按钮文字 \(suffix)，当前窗口文字 \(labels.map(\.string))")
        let box = try #require(try label.boundingBox(for: label.string.startIndex..<label.string.endIndex)).boundingBox
        let point = host.convert(CGPoint(x: host.bounds.width * box.midX,
            y: host.bounds.height * (host.isFlipped ? 1 - box.midY : box.midY)), to: nil)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                eventNumber: 1, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0))
            window.sendEvent(event)
        }
    }
    try press(suffix: "归档 1 项")
    try await Task.sleep(for: .milliseconds(400))
    #expect(!fm.fileExists(atPath: file.path))
    try press(suffix: "整理记录")
    try await Task.sleep(for: .milliseconds(300))
    #expect(installers.page == .history && plugins.page == .installers)
    try press(suffix: "销本批")
    try await Task.sleep(for: .milliseconds(350))
    #expect(try Data(contentsOf: file) == Data("fixture".utf8))
    sidebar.selectRowIndexes(IndexSet(integer: libraryRow), byExtendingSelection: false)
    try await Task.sleep(for: .milliseconds(250))
    #expect(plugins.page == .library && host.window === window)
}
