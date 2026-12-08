import AppKit
import Darwin
import Foundation
import InstallerShelfCore
import InstallerShelfWorkflow
import SwiftUI
@testable import PluginShelf
@testable import RackCore

@main
@MainActor
struct AppRunLoopProbe {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let delegate = ProbeDelegate()
        app.delegate = delegate
        app.run()
    }
}

@MainActor
final class ProbeDelegate: NSObject, NSApplicationDelegate {
    let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
    var window: NSWindow?
    let suite = "test.PluginShelf.Standalone." + UUID().uuidString

    func applicationDidFinishLaunching(_ notification: Notification) {
        Task { @MainActor in
            do {
                try await run()
                NSApplication.shared.terminate(nil)
            } catch {
                FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
                exit(EXIT_FAILURE)
            }
        }
    }

    func run() async throws {
        let defaults = UserDefaults(suiteName: suite)!
        defer {
            window?.close()
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: root)
        }
        let downloads = root.appendingPathComponent("Downloads")
        try FileManager.default.createDirectory(at: downloads, withIntermediateDirectories: true)
        for index in 0..<300 { try Data("probe".utf8).write(to: downloads.appendingPathComponent("Package \(index).pkg")) }
        let layout = RackCore.Layout(user: root.appendingPathComponent("User"), system: root.appendingPathComponent("System"),
            applications: root.appendingPathComponent("Apps"), store: root.appendingPathComponent("State"))
        let plugins = Model(layout: layout, defaults: defaults)
        plugins.inventory.plugins = (0..<1200).map { index in
            let name = ["Echo", "Stone", "Delay", "Keys"][index % 4] + " \(index)"
            return Plugin(path: "/Fixture/" + name + ".vst3", name: name, format: .vst3, scope: "当前用户",
                          version: "1.0", bundleID: "test.plugin.\(index)", modified: Date(), link: false)
        }
        plugins.inventoryReady = true
        plugins.receiptReady = true
        let installers = ShelfModel(store: ShelfStore(locations: ShelfLocations(downloads: downloads, stateDirectory: root.appendingPathComponent("Installers"))))
        _ = await installers.readSnapshot()
        let host = NSHostingView(rootView: MainView().environment(plugins).environmentObject(installers).defaultAppStorage(defaults))
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1280, height: 740), styleMask: [.titled, .closable, .resizable],
                         backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.title = "PluginShelf test fixtures"
        w.contentView = host
        window = w
        w.makeKeyAndOrderFront(nil)
        let seconds = Int(CommandLine.arguments[2]) ?? 60
        let clock = ContinuousClock()
        let start = clock.now
        var next = start + .seconds(30)
        var cycle = 0, recoveries = 0
        var memory: [UInt64] = []
        let fixturePaths = try createPlugIns(layout: layout)
        var drawTimes: [UInt64] = []
        while clock.now - start < .seconds(seconds) {
            let began = DispatchTime.now().uptimeNanoseconds
            autoreleasepool {
                switch cycle % 6 {
                case 0:
                    plugins.page = .library
                    plugins.query = ["", "Keys", "Echo", "missing"][cycle / 6 % 4]
                    plugins.catalogOrder = [.name, .newest, .vendor, .version][cycle / 6 % 4]
                case 1:
                    if let visible = plugins.visibleCatalog.first { plugins.selected = [visible.id] }
                    if let table = firstLargeTable(in: host) {
                        table.scrollRowToVisible((cycle * 7) % table.numberOfRows)
                    }
                case 2:
                    plugins.page = .installers
                    installers.page = cycle.isMultiple(of: 4) ? .inbox : .archive
                    installers.query = cycle.isMultiple(of: 5) ? "Pack" : ""
                case 3:
                    if installers.page == .inbox { installers.toggleAll(installers.visibleItems) }
                case 4:
                    if cycle % 12 == 4 {
                        let dark = cycle % 24 == 4
                        w.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                        w.setContentSize(NSSize(width: dark ? 890 : 1280, height: dark ? 560 : 740))
                    }
                default:
                    plugins.page = cycle.isMultiple(of: 5) ? .snapshots : .vault
                }
            }
            if cycle.isMultiple(of: 72) {
                try await Task.detached { try checkRecovery(layout, paths: fixturePaths) }.value
                recoveries += 1
            }
            drawTimes.append(DispatchTime.now().uptimeNanoseconds - began)
            try await Task.sleep(for: .milliseconds(70))
            cycle += 1
            if clock.now >= next {
                let value = try footprint()
                memory.append(value)
                write("SOAK_PROGRESS\tcycles=\(cycle)\trecoveries=\(recoveries)\tfootprint=\(value)")
                next = clock.now + .seconds(30)
            }
        }
        guard cycle >= 15, recoveries > 0, installers.loadError == nil, plugins.busy == nil else {
            throw ShelfError("Native soak did not complete the workflow.")
        }
        let values = drawTimes.sorted()
        let p95 = values[max(0, Int(ceil(Double(values.count) * 0.95)) - 1)]
        let end = try footprint()
        let peak = max(memory.max() ?? end, end)
        write("SOAK_RESULT\tseconds=\(seconds)\tcycles=\(cycle)\trecoveries=\(recoveries)"
            + "\tp95ActionMs=\(Double(p95) / 1_000_000)\twarmBytes=\(memory.first ?? end)\tpeakBytes=\(peak)\tfinalBytes=\(end)")
    }

    private func firstLargeTable(in view: NSView) -> NSTableView? {
        guard !view.isHidden else { return nil }
        if let table = view as? NSTableView, table.numberOfRows > 100 { return table }
        return view.subviews.lazy.compactMap(firstLargeTable).first
    }

    private func footprint() throws -> UInt64 {
        var stats = task_vm_info_data_t()
        let capacity = MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size
        var count = mach_msg_type_number_t(capacity)
        let code = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: capacity) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard code == KERN_SUCCESS else { throw ShelfError("Unable to measure test process memory.") }
        return stats.phys_footprint
    }

    private func write(_ line: String) {
        FileHandle.standardOutput.write(Data((line + "\n").utf8))
    }
}

private func createPlugIns(layout: RackCore.Layout) throws -> [URL] {
    let files = FileManager.default
    return try (0..<18).map { index in
        let format = Format.allCases[index % Format.allCases.count]
        let directory = layout.root(format, user: index.isMultiple(of: 2))
        try files.createDirectory(at: directory, withIntermediateDirectories: true)
        let path = directory.appendingPathComponent("Fixture \(index)." + format.suffix)
        try Data(path.lastPathComponent.utf8).write(to: path)
        return path
    }
}

private func checkRecovery(_ layout: RackCore.Layout, paths: [URL]) throws {
    let vault = Vault(layout)
    let plan = try vault.hostPreview(customRoots: [], protected: [])
    guard plan.files.count == paths.count else { throw ShelfError("Soak fixture count differs.") }
    let batch = try vault.hideFromHosts(plan, expectedSession: nil)
    let hidden = try vault.hostPreview(customRoots: [], protected: []).count == 0
    let restored = try vault.restoreHostVisibility(batch.id)
    guard hidden, restored.hostRecoveryCount == 0 else { throw ShelfError("Soak recovery did not restore its own batch.") }
    for path in paths {
        guard try Data(contentsOf: path) == Data(path.lastPathComponent.utf8) else {
            throw ShelfError("Restored fixture contents differ.")
        }
    }
}
