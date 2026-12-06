import AppKit
import Darwin
import InstallerShelfWorkflow
import SwiftUI
import Testing
@testable import PluginShelf
@testable import RackCore

private let stressSeconds = ProcessInfo.processInfo.environment["PLUGIN_SHELF_SOAK_SECONDS"].flatMap(Int.init) ?? 0

@MainActor @Test(.enabled(if: stressSeconds > 0))
func nativeWorkspaceSoak() async throws {
    try #require((15...1800).contains(stressSeconds))
    _ = NSApplication.shared
    let fixture = try PerformanceFixture()
    let installed = try fixture.createPlugins(18)
    try fixture.createInstallers(300)
    let plugins = Model(layout: fixture.layout, defaults: fixture.defaults)
    let installers = ShelfModel(store: fixture.store)
    try #require(await installers.readSnapshot())
    plugins.inventory.plugins = PerformanceFixture.plugins(1_200)
    plugins.inventoryReady = true
    plugins.receiptReady = true
    let items = plugins.visibleCatalog
    let host = NSHostingView(rootView: MainView().environment(plugins).environmentObject(installers)
        .defaultAppStorage(fixture.defaults).environment(\.locale, Locale(identifier: "zh_CN")))
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1280, height: 740),
                          styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = host
    window.makeKeyAndOrderFront(nil)
    defer { window.close() }

    func draw() async throws {
        try await Task.sleep(for: .milliseconds(16))
        host.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
    }
    func table(in view: NSView) -> NSTableView? {
        if let table = view as? NSTableView, table.numberOfRows > 100 { return table }
        return view.subviews.lazy.compactMap(table).first
    }

    let clock = ContinuousClock()
    let start = clock.now
    var warmedBytes: UInt64?, peak: UInt64 = 0
    var elapsed: [UInt64] = []
    var cycles = 0, vaultRuns = 0
    var nextReport = start + .seconds(30)
    while clock.now - start < .seconds(stressSeconds) {
        let began = DispatchTime.now().uptimeNanoseconds
        plugins.page = .library
        plugins.query = ["", "Echo", "type:fx", "vendor:NI", "SAND", "not here"][cycles % 6]
        plugins.catalogOrder = [CatalogOrder.name, .vendor, .newest, .version][cycles % 4]
        plugins.selected = [items[(cycles * 17) % items.count].id]
        try await draw()
        if let table = table(in: host) {
            table.scrollRowToVisible((cycles * 31) % table.numberOfRows)
            try await draw()
        }

        plugins.page = .installers
        installers.page = cycles % 9 == 0 ? .history : cycles % 7 == 0 ? .archive : .inbox
        installers.query = cycles.isMultiple(of: 2) ? "Serum" : ""
        installers.order = cycles.isMultiple(of: 2) ? .name : .largest
        try await draw()
        if installers.page == .inbox && cycles.isMultiple(of: 3) {
            installers.toggleAll(installers.visibleItems)
            try await draw()
        }

        if cycles.isMultiple(of: 5) {
            let dark = cycles.isMultiple(of: 10)
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            window.setContentSize(NSSize(width: dark ? 890 : 1280, height: dark ? 560 : 740))
            plugins.page = cycles.isMultiple(of: 2) ? .snapshots : .vault
            try await draw()
        }

        if cycles.isMultiple(of: 24) {
            let layout = fixture.layout
            let verified = try await Task.detached {
                let vault = Vault(layout)
                let plan = try vault.hostPreview(customRoots: [], protected: [])
                guard plan.files.count == installed.count else { throw ShelfError("Soak fixture count differs") }
                let batch = try vault.hideFromHosts(plan, expectedSession: nil)
                let hidden = try vault.hostPreview(customRoots: [], protected: []).count == 0
                let restored = try vault.restoreHostVisibility(batch.id)
                return hidden && restored.hostRecoveryCount == 0 && scan(layout).plugins.count == installed.count
            }.value
            try #require(verified)
            vaultRuns += 1
        }
        let measurement = residentFootprint()
        if cycles == 12 { warmedBytes = measurement }
        if cycles > 12 { peak = max(peak, measurement ?? 0) }
        elapsed.append(DispatchTime.now().uptimeNanoseconds - began)
        cycles += 1
        if clock.now >= nextReport {
            print("SOAK_PROGRESS\tcycles=\(cycles)\tvault=\(vaultRuns)\tfootprint=\(measurement ?? 0)")
            nextReport = clock.now + .seconds(30)
        }
    }
    let ordered = elapsed.sorted()
    let p95 = ordered[max(0, Int(ceil(Double(ordered.count) * 0.95)) - 1)] / 1_000_000
    print("SOAK_RESULT\tseconds=\(stressSeconds)\tcycles=\(cycles)\tvault=\(vaultRuns)\tp95CycleMs=\(p95)"
        + "\twarmedBytes=\(warmedBytes ?? 0)\tpeakBytes=\(peak)\tfinalBytes=\(residentFootprint() ?? 0)")
    #expect(cycles >= 15)
    #expect(plugins.busy == nil && installers.loadError == nil)
    #expect(try Vault(fixture.layout).history().allSatisfy { $0.hostRecoveryCount == 0 })
    #expect(installed.allSatisfy { FileManager.default.fileExists(atPath: $0.path) })
}

private func residentFootprint() -> UInt64? {
    var info = task_vm_info_data_t()
    var size = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
    let capacity = Int(size)
    let result = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: capacity) { pointer in
            task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), pointer, &size)
        }
    }
    return result == KERN_SUCCESS ? info.phys_footprint : nil
}
