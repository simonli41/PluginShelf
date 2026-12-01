import AppKit
import InstallerShelfCore
import SwiftUI

public enum ShelfPage: String, CaseIterable, Identifiable {
    case inbox = "待整理"
    case archive = "已归档"
    case history = "整理记录"

    public var id: Self { self }
    public var symbol: String {
        switch self {
        case .inbox: return "tray.and.arrow.down"
        case .archive: return "archivebox"
        case .history: return "clock.arrow.circlepath"
        }
    }
}

public enum ShelfScope: String, CaseIterable, Identifiable {
    case ready = "可归档"
    case review = "待确认"
    case kept = "已保留"

    public var id: Self { self }
    public var symbol: String {
        switch self {
        case .ready: return "line.3.horizontal.decrease"
        case .review: return "questionmark.circle"
        case .kept: return "pin"
        }
    }

    func matches(_ item: InstallerItem) -> Bool {
        switch self {
        case .ready: return !item.isRetained && !item.needsReview
        case .review: return !item.isRetained && item.needsReview
        case .kept: return item.isRetained
        }
    }
}

public enum ShelfFormat: String, Hashable {
    case all = "全部格式"
    case disk = "DMG"
    case package = "PKG"
    case compressed = "压缩包"
    case zip = "ZIP"
    case rar = "RAR"
    case sevenZip = "7z"
    case xip = "XIP"
    case folder = "文件夹"
    case other = "其他"

    public static let categories: [Self] = [.all, .disk, .package, .compressed, .folder, .other]
    public static let compressionFormats: [Self] = [.zip, .rar, .sevenZip, .xip]

    public var category: Self { Self.compressionFormats.contains(self) ? .compressed : self }

    func matches(_ item: InstallerItem) -> Bool {
        switch self {
        case .all: return true
        case .disk: return item.kind == .diskImage
        case .package: return item.kind == .package
        case .compressed: return Self.compressionFormats.contains { $0.matches(item) }
        case .zip, .rar, .sevenZip, .xip: return item.kind == .compressed && item.format == rawValue
        case .folder: return item.kind == .folder
        case .other:
            return item.kind != .diskImage && item.kind != .package && item.kind != .folder
                && !Self.compressed.matches(item)
        }
    }
}

public struct InstallerFileRow: Identifiable, Sendable {
    public let item: InstallerItem
    public let isChecked: Bool
    public var id: String { item.id }
    var checkRank: Int { isChecked ? 1 : 0 }
}

public enum ShelfOrder: String, CaseIterable {
    case name = "名称"
    case recent = "修改日期"
    case largest = "大小"
    case format = "格式"
    case checked = "勾选"

    public var comparator: KeyPathComparator<InstallerFileRow> {
        switch self {
        case .name: return KeyPathComparator(\.item.name, comparator: .localizedStandard)
        case .format: return KeyPathComparator(\.item.format, comparator: .localizedStandard)
        case .recent: return KeyPathComparator(\.item.modified, order: .reverse)
        case .largest: return KeyPathComparator(\.item.bytes, order: .reverse)
        case .checked: return KeyPathComparator(\.checkRank, order: .reverse)
        }
    }
}

public struct ShelfNotice: Identifiable {
    public let id = UUID()
    public let title: String
    public var batchID: UUID?
    public var issues: [OperationIssue] = []
}

@MainActor
public final class ShelfModel: ObservableObject {
    @Published public var page: ShelfPage = .inbox {
        didSet {
            guard page != oldValue else { return }
            query = ""
            format = .all
            selectedItemID = nil
            if order == .checked && page != .inbox { order = .name }
        }
    }
    @Published public var scope: ShelfScope = .ready {
        didSet {
            if scope != oldValue && format.category != .compressed { format = .all }
            if scope == .kept && order == .checked { order = .name }
        }
    }
    @Published public var format: ShelfFormat = .all
    @Published public var fileSort = ShelfOrder.name.comparator
    public var order: ShelfOrder {
        get { ShelfOrder.allCases.first { $0.comparator.keyPath == fileSort.keyPath } ?? .name }
        set { fileSort = newValue.comparator }
    }
    @Published public var query = ""
    @Published public var selectedItemID: String?
    @Published public var selectedBatchID: UUID?
    @Published public var searchRequest: UUID?
    @Published public var presentedIssues: ShelfNotice?
    @Published public private(set) var notice: ShelfNotice?
    @Published public private(set) var busy: String?
    @Published public private(set) var snapshot: ShelfSnapshot?
    @Published public private(set) var loadError: String?
    @Published private var checks: [String: Check] = [:]

    @Published public private(set) var audioGeneration = 0
    @Published private var audioResults: [URL: AudioPluginInspection] = [:]
    @Published private var audioWork: [URL: Task<AudioPluginInspection, Never>] = [:]
    @Published public var recognitionReport: PluginRecognitionReport?
    private var recognitionTask: Task<Void, Never>?
    private let audioInspector = AudioPluginInspector()
    @Published private var store: ShelfStore
    private let defaultLocations: ShelfLocations
    private let defaults: UserDefaults?
    private static let folderKey = "installerManagedFolder.v1"
    public var locations: ShelfLocations { store.locations }
    public var isDefaultFolder: Bool { locations.stateDirectory == defaultLocations.stateDirectory }
    public var folderName: String { isDefaultFolder ? "下载" : locations.downloads.lastPathComponent }
    public var retainAction: String { isDefaultFolder ? "留在下载" : "留在原处" }
    public var restoreAction: String { isDefaultFolder ? "恢复到下载" : "恢复到原目录" }

    public convenience init() { self.init(store: ShelfStore(), defaults: .standard) }

    public init(store: ShelfStore, defaults: UserDefaults? = nil) {
        self.defaults = defaults
        defaultLocations = store.locations
        if let data = defaults?.data(forKey: Self.folderKey),
           let folder = try? PropertyListDecoder().decode(ManagedInstallerFolder.self, from: data),
           let locations = folder.locations(relativeTo: store.locations) {
            self.store = ShelfStore(locations: locations)
        } else {
            self.store = store
        }
    }

    public func chooseFolder(_ url: URL) {
        guard busy == nil else { return }
        if url.standardizedFileURL.resolvingSymlinksInPath().path == defaultLocations.downloads.standardizedFileURL.resolvingSymlinksInPath().path {
            restoreDefaultFolder()
            return
        }
        busy = "正在读取所选文件夹"
        Task {
            defer { busy = nil }
            do {
                let folder = try await Task.detached { try ManagedInstallerFolder(url) }.value
                guard let locations = folder.locations(relativeTo: defaultLocations) else { throw CocoaError(.fileReadCorruptFile) }
                let next = ShelfStore(locations: locations)
                let snapshot = try await next.snapshot()
                let data = try PropertyListEncoder().encode(folder)
                defaults?.set(data, forKey: Self.folderKey)
                switchStore(to: next)
                apply(snapshot)
            } catch {
                showIssues("无法使用所选文件夹", message: url.path + "\n" + error.localizedDescription)
            }
        }
    }

    public func restoreDefaultFolder() {
        guard busy == nil else { return }
        defaults?.removeObject(forKey: Self.folderKey)
        switchStore(to: ShelfStore(locations: defaultLocations))
        refresh()
    }

    private func switchStore(to next: ShelfStore) {
        invalidateAudioResults()
        checks.removeAll()
        snapshot = nil
        selectedItemID = nil
        selectedBatchID = nil
        notice = nil
        loadError = nil
        presentedIssues = nil
        recognitionReport = nil
        page = .inbox
        scope = .ready
        query = ""
        format = .all
        store = next
    }

    public var visibleItems: [InstallerItem] { visibleRows.map(\.item) }

    public var visibleRows: [InstallerFileRow] {
        let items = page == .archive ? snapshot?.archived : snapshot?.downloads.filter(scope.matches)
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return (items ?? []).filter { item in
            format.matches(item) && (search.isEmpty || item.name.localizedStandardContains(search)
                                      || item.origin?.originalName.localizedStandardContains(search) == true)
        }.map { InstallerFileRow(item: $0, isChecked: page == .inbox && isChecked($0)) }
        .sorted { lhs, rhs in
            if fileSort.keyPath == \InstallerFileRow.item.bytes, (lhs.item.bytes == nil) != (rhs.item.bytes == nil) {
                return lhs.item.bytes != nil
            }
            let result = fileSort.compare(lhs, rhs)
            if result != .orderedSame { return result == .orderedAscending }
            let names = lhs.item.name.localizedStandardCompare(rhs.item.name)
            return names == .orderedSame ? lhs.id < rhs.id : names == .orderedAscending
        }
    }

    public var checkedItems: [InstallerItem] {
        page == .inbox ? visibleRows.filter(\.isChecked).map(\.item) : []
    }

    public var canArchive: Bool {
        guard busy == nil, loadError == nil, let snapshot, snapshot.journalWarning == nil else { return false }
        if case .unavailable = snapshot.availability { return false }
        return true
    }

    public var archiveExists: Bool {
        if case .available? = snapshot?.availability { return true }
        return false
    }

    public func count(in scope: ShelfScope) -> Int {
        snapshot?.downloads.filter(scope.matches).count ?? 0
    }

    public func isChecked(_ item: InstallerItem) -> Bool {
        guard !item.isRetained else { return false }
        if let check = checks[item.id], check.identity == item.identity { return check.value }
        return !item.needsReview
    }

    public func setChecked(_ checked: Bool, for item: InstallerItem) {
        checks[item.id] = Check(identity: item.identity, value: checked)
    }

    public func toggleAll(_ items: [InstallerItem]) {
        guard !items.isEmpty else { return }
        let checked = !items.allSatisfy(isChecked)
        var updated = checks
        for item in items {
            updated[item.id] = Check(identity: item.identity, value: checked)
        }
        checks = updated
    }

    public func focusSearch() {
        if page == .history { page = .inbox }
        searchRequest = UUID()
    }

    public func start() {
        guard snapshot == nil, busy == nil else { return }
        refresh()
    }

    public func refresh() {
        guard busy == nil else { return }
        busy = "正在扫描「\(folderName)」"
        Task {
            await readSnapshot()
            busy = nil
        }
    }

    public func archiveChecked() {
        let items = checkedItems
        guard canArchive, !items.isEmpty else { return }
        perform("正在归档") {
            let report = try await $0.archive(items)
            return ShelfNotice(title: report.count > 0 ? "已归档 \(report.count) 项" : "本次未归档项目",
                               batchID: report.batchID, issues: report.issues)
        }
    }

    public func restore(batchID: UUID, entryID: UUID? = nil) {
        perform("正在恢复") {
            let report = try await $0.restore(batchID: batchID, entries: entryID.map { [$0] })
            return ShelfNotice(title: report.count > 0 ? "已恢复 \(report.count) 项" : "本次未恢复项目",
                               issues: report.issues)
        }
    }

    public func toggleRetained(_ item: InstallerItem) {
        let retainedTitle = isDefaultFolder ? "已设为留在下载" : "已设为留在原处"
        perform("正在更新保留项目") {
            try await $0.setRetained(!item.isRetained, item: item)
            return ShelfNotice(title: item.isRetained ? "已重新纳入待整理" : retainedTitle)
        }
    }

    public func showIssues(_ title: String, message: String) {
        presentedIssues = ShelfNotice(title: title, issues: [OperationIssue(item: "", message: message)])
    }

    public func itemURL(_ item: InstallerItem, on page: ShelfPage) -> URL {
        (page == .archive ? locations.archive : locations.downloads).appendingPathComponent(item.name)
    }

    public func audioResult(_ item: InstallerItem, on page: ShelfPage) -> AudioPluginInspection {
        audioResults[itemURL(item, on: page)] ?? .initial(for: item)
    }

    public func isCheckingAudio(_ item: InstallerItem, on page: ShelfPage) -> Bool {
        audioWork[itemURL(item, on: page)] != nil
    }

    public func checkAudio(_ item: InstallerItem, on page: ShelfPage, includingDiskImage: Bool = false) async {
        let url = itemURL(item, on: page)
        guard recognitionTask == nil, !Task.isCancelled, !item.isDiskImage || includingDiskImage else { return }
        let items = page == .archive ? snapshot?.archived : snapshot?.downloads
        guard let current = items?.first(where: { $0.id == item.id }), current.identity == item.identity,
              current.modified == item.modified, current.bytes == item.bytes else { return }
        if let running = audioWork[url] {
            _ = await running.value
            return
        }
        guard audioResults[url] == nil || includingDiskImage else { return }
        let generation = audioGeneration
        let inspector = audioInspector
        let task = Task { await inspector.inspect(item, at: url, includingDiskImage: includingDiskImage) }
        audioWork[url] = task
        let result = await task.value
        guard generation == audioGeneration else { return }
        audioResults[url] = result
        audioWork[url] = nil
    }

    public func startPluginRecognition() {
        guard busy == nil else { return }
        let report = PluginRecognitionReport()
        recognitionReport = report
        busy = "正在识别插件安装包"
        invalidateAudioResults()
        recognitionTask = Task {
            var completedResults: [URL: AudioPluginInspection] = [:]
            defer {
                audioResults = completedResults
                recognitionTask = nil
                busy = nil
                audioGeneration += 1
            }
            do {
                try Task.checkCancellation()
                let updated = try await store.snapshot()
                try Task.checkCancellation()
                apply(updated)
                if case let .unavailable(reason) = updated.availability {
                    report.archiveWarning = "无法检查归档文件夹。" + reason
                }
                report.pendingDownloads = updated.pendingDownloads
                report.total = updated.downloads.count + updated.archived.count
                report.phase = .scanning
                for (page, items) in [(ShelfPage.inbox, updated.downloads), (.archive, updated.archived)] {
                    for item in items.sorted(by: { $0.name.localizedStandardCompare($1.name) == .orderedAscending }) {
                        try Task.checkCancellation()
                        let url = itemURL(item, on: page)
                        report.currentName = item.name
                        let inspection = await audioInspector.inspect(item, at: url, includingDiskImage: true)
                        try Task.checkCancellation()
                        completedResults[url] = inspection
                        report.append(.init(url: url, item: item, page: page, inspection: inspection))
                    }
                }
                report.phase = .complete
            } catch is CancellationError {
                report.phase = .stopped
            } catch {
                let message = scanMessage(error)
                report.phase = .failed(message)
                loadError = message
                snapshot = nil
            }
        }
    }

    public func stopPluginRecognition() {
        guard let recognitionTask else { return }
        recognitionReport?.phase = .stopping
        recognitionTask.cancel()
    }

    public func reveal(_ item: InstallerItem, on page: ShelfPage) {
        NSWorkspace.shared.activateFileViewerSelecting([itemURL(item, on: page)])
    }

    public func copyPath(_ item: InstallerItem, on page: ShelfPage) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(itemURL(item, on: page).path, forType: .string)
    }

    public func dismissNotice() { notice = nil }

    @discardableResult
    public func readSnapshot() async -> Bool {
        if let recognitionTask {
            await recognitionTask.value
        }
        let source = store
        defer { if source === store { invalidateAudioResults() } }
        do {
            let updated = try await source.snapshot()
            guard source === store else { return false }
            apply(updated)
            return true
        } catch {
            guard source === store else { return false }
            snapshot = nil
            loadError = scanMessage(error)
            return false
        }
    }

    private func apply(_ updated: ShelfSnapshot) {
        let identities = Dictionary(uniqueKeysWithValues: updated.downloads.map { ($0.id, $0.identity) })
        checks = checks.filter { identities[$0.key] == $0.value.identity }
        snapshot = updated
        loadError = nil
    }

    private func invalidateAudioResults() {
        for task in audioWork.values { task.cancel() }
        audioWork.removeAll()
        audioResults.removeAll()
        audioGeneration += 1
    }

    private func perform(_ status: String, action: @escaping (ShelfStore) async throws -> ShelfNotice) {
        guard busy == nil, snapshot?.journalWarning == nil else { return }
        busy = status
        Task {
            do {
                notice = try await action(store)
            } catch {
                notice = ShelfNotice(title: "操作未完成", issues: [OperationIssue(item: "", message: error.localizedDescription)])
            }
            await readSnapshot()
            busy = nil
        }
    }

    private func scanMessage(_ error: Error) -> String {
        guard let diskError = error as? POSIXError else { return error.localizedDescription }
        switch diskError.code {
        case .EPERM, .EACCES: return "请在「系统设置 → 隐私与安全性 → 文件与文件夹」允许访问「\(folderName)」，或重新选择管理目录。"
        case .ENOENT, .ENOTDIR: return "找不到管理目录「\(locations.downloads.path)」。请确认文件夹或外置磁盘可用，或重新选择目录。"
        default: return error.localizedDescription
        }
    }

    private struct Check {
        let identity: FileIdentity
        let value: Bool
    }
}
