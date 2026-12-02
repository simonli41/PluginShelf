import Foundation
import Darwin

public struct Entry: Codable, Identifiable, Sendable {
    public let id: UUID
    public let original: String
    public let role: Role
    public let receipt: String?
    let identity: Identity
    public var state: State
    public var note: String
    public var trashPath: String?
    public var organizedPath: String?
    public enum State: String, Codable, Sendable {
        case planned = "待执行", organized = "已整理", stored = "已停用", restored = "已恢复", trashed = "已移至废纸篓", failed = "未完成", missing = "需核查"
    }
}
public struct Batch: Codable, Identifiable, Sendable {
    public let id: UUID
    public let date: Date
    public var entries: [Entry]
}

public struct Vault: Sendable {
    public let layout: Layout
    public init(_ layout: Layout) { self.layout = layout }
    private var fm: FileManager { .default }
    private var batches: URL { layout.store.appendingPathComponent("Batches") }
    private func folder(_ id: UUID) -> URL { batches.appendingPathComponent(id.uuidString) }
    private func manifest(_ id: UUID) -> URL { folder(id).appendingPathComponent("manifest.json") }
    public func payload(_ batch: UUID, _ item: Entry) -> URL {
        if let path = item.organizedPath { return URL(fileURLWithPath: path) }
        return folder(batch).appendingPathComponent(item.id.uuidString).appendingPathComponent(URL(fileURLWithPath: item.original).lastPathComponent)
    }
    private func lock<T>(_ body: () throws -> T) throws -> T {
        try plainAncestors(batches.appendingPathComponent("lock"))
        try fm.createDirectory(at: batches, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let fd = open(layout.store.appendingPathComponent(".lock").path, O_NOFOLLOW | O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw ShelfError("无法打开恢复区锁文件") }
        defer { close(fd) }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else { throw ShelfError("另一个操作正在使用恢复区，请稍后重试") }
        defer { _ = flock(fd, LOCK_UN) }
        return try body()
    }
    private func save(_ batch: Batch) throws {
        try JSONEncoder().encode(batch).write(to: manifest(batch.id), options: .atomic)
    }
    private func load(_ id: UUID) throws -> Batch {
        let file = manifest(id)
        try plainAncestors(file)
        guard try Identity.read(file.path).isFile else { throw ShelfError("操作记录类型异常") }
        var batch = try JSONDecoder().decode(Batch.self, from: Data(contentsOf: file))
        guard batch.id == id, Set(batch.entries.map(\.id)).count == batch.entries.count else { throw ShelfError("操作记录损坏") }
        for i in batch.entries.indices {
            let e = batch.entries[i], dest = payload(id, e)
            try validatePath(e.original, e.role, e.receipt)
            if e.organizedPath != nil {
                try Organizer.validatePaths(layout, from: URL(fileURLWithPath: e.original), to: dest)
            }
            try plainAncestors(dest)
            if let node = try? Identity.read(dest.path) {
                if node.sameObject(e.identity) { batch.entries[i].state = e.organizedPath == nil ? .stored : .organized }
                else { batch.entries[i].state = .missing; batch.entries[i].note = "暂存位置的文件已被替换" }
            } else if e.state == .planned || e.state == .stored || e.state == .organized || e.state == .missing {
                if let source = try? Identity.read(e.original), source.sameObject(e.identity) {
                    batch.entries[i].state = e.state == .planned ? .failed : .restored
                } else {
                    batch.entries[i].state = .missing
                    batch.entries[i].note = "原位和暂存位置都无法核对，请检查 Finder 废纸篓及备份"
                }
            }
        }
        return batch
    }
    public func history() throws -> [Batch] {
        let (records, issues) = try readHistory()
        if !issues.isEmpty { throw ShelfError(issues.joined(separator: "\n")) }
        return records
    }
    public func readHistory() throws -> ([Batch], [String]) {
        guard fm.fileExists(atPath: batches.path) else { return ([], []) }
        return try lock {
            var records: [Batch] = [], issues: [String] = []
            for url in try fm.contentsOfDirectory(at: batches, includingPropertiesForKeys: nil) {
                guard let id = UUID(uuidString: url.lastPathComponent) else { continue }
                do { records.append(try load(id)) }
                catch { issues.append("无法读取批次 " + url.path + " · " + error.localizedDescription) }
            }
            return (records.sorted { $0.date > $1.date }, issues)
        }
    }
    private func validatePath(_ path: String, _ role: Role, _ receipt: String?) throws {
        guard path.hasPrefix("/"), !path.split(separator: "/").contains(where: { $0 == "." || $0 == ".." }),
              !path.contains("//"), !path.contains("\0"), !path.hasSuffix("/") else { throw ShelfError("路径无效") }
        let allowed: Bool
        switch role {
        case .plugin: allowed = layout.format(at: path) != nil
        case .companion: allowed = receipt != nil && layout.standalone(path)
        case .support, .emptyDirectory: allowed = receipt != nil && layout.supportFile(path) && !Receipts.insideForeignBundle(path)
        case .preference:
            let url = URL(fileURLWithPath: path)
            allowed = receipt != nil && url.pathExtension == "plist" &&
                url.deletingLastPathComponent().path == layout.libraries[0].appendingPathComponent("Preferences").path &&
                Receipts.validPreferenceID(url.deletingPathExtension().lastPathComponent)
        }
        guard allowed else { throw ShelfError("超出可操作范围：" + path) }
    }
    // renamex_np is atomic, refuses collisions and never silently copies across volumes.
    private func move(_ src: URL, _ dest: URL, finder: Bool) throws {
        try plainAncestors(src); try plainAncestors(dest)
        guard renamex_np(src.path, dest.path, UInt32(RENAME_EXCL)) == 0 else {
            let code = errno
            if finder && (code == EACCES || code == EPERM) {
                guard (try Identity.read(src.path)).device == (try Identity.read(dest.deletingLastPathComponent().path)).device,
                      src.lastPathComponent == dest.lastPathComponent else { throw ShelfError("授权移动仅支持同一卷上的同名项目") }
                let script = """
                on run argv
                    set sourceItem to POSIX file (item 1 of argv) as alias
                    set targetFolder to POSIX file (item 2 of argv) as alias
                    tell application "Finder" to move sourceItem to targetFolder without replacing
                end run
                """
                let p = Process(), errors = Pipe()
                p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
                p.arguments = ["-e", script, src.path, dest.deletingLastPathComponent().path]
                p.standardError = errors; p.standardOutput = FileHandle.nullDevice
                try p.run()
                let data = errors.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                guard p.terminationStatus == 0 else { throw ShelfError(String(decoding: data, as: UTF8.self)) }
                return
            }
            throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
        }
    }
    public func stage(_ items: [Candidate], finder: Bool = false,
                      owners: (String) throws -> Set<String> = { try Receipts().ownership(of: $0) },
                      progress: (String) -> Void = { _ in }) throws -> Batch {
        guard !items.isEmpty, Set(items.map(\.path)).count == items.count else { throw ShelfError("请选择互不重复的项目") }
        return try lock {
            var batch = Batch(id: UUID(), date: Date(), entries: [])
            for item in items {
                try validatePath(item.path, item.role, item.receipt)
                batch.entries.append(Entry(id: UUID(), original: item.path, role: item.role, receipt: item.receipt,
                                           identity: item.identity, state: .planned, note: ""))
            }
            try fm.createDirectory(at: folder(batch.id), withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            try save(batch)
            for i in batch.entries.indices {
                let entry = batch.entries[i], src = URL(fileURLWithPath: entry.original), dest = payload(batch.id, entry)
                do {
                    try Task.checkCancellation()
                    progress(entry.original)
                    try Task.checkCancellation()
                    try plainAncestors(src)
                    guard try Identity.read(src.path) == entry.identity else { throw ShelfError("预览后文件发生变化，请重新扫描") }
                    if [.support, .preference].contains(entry.role) && !entry.identity.isFile { throw ShelfError("关联文件类型已变化") }
                    if entry.role == .emptyDirectory {
                        guard entry.identity.isDirectory, try fm.contentsOfDirectory(atPath: src.path).isEmpty else { throw ShelfError("目录并非空目录") }
                    }
                    if entry.role == .preference {
                        guard try items[i].accepts(owners(src.path)) else { throw ShelfError("偏好文件存在其他收据归属") }
                    } else if let id = entry.receipt {
                        try verifyTree(src, receipt: id, owners: owners)
                    }
                    try fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
                    guard try Identity.read(src.path) == entry.identity else { throw ShelfError("核对期间文件发生变化") }
                    // A Finder alias to a symlink may resolve its target. Keep links on the native move path.
                    try move(src, dest, finder: finder && !entry.identity.isLink)
                    guard try Identity.read(dest.path).sameObject(entry.identity) else { throw ShelfError("移动结果需人工核对") }
                    batch.entries[i].state = .stored
                } catch is CancellationError where Task.isCancelled {
                    for remaining in i..<batch.entries.endIndex {
                        batch.entries[remaining].state = .failed
                        batch.entries[remaining].note = "已取消此项目的移动"
                    }
                    try save(batch)
                    break
                } catch {
                    batch.entries[i].state = .failed; batch.entries[i].note = error.localizedDescription
                }
                try save(batch)
            }
            return batch
        }
    }
    public func organize(_ plan: OrganizationPlan,
                         owners: (String) throws -> Set<String> = { try Receipts().ownership(of: $0) }) throws -> Batch {
        guard !plan.moves.isEmpty else { throw ShelfError("没有可整理的插件") }
        return try lock {
            var batch = Batch(id: UUID(), date: Date(), entries: plan.moves.map {
                Entry(id: UUID(), original: $0.original, role: .plugin, receipt: nil, identity: $0.identity,
                      state: .planned, note: "", organizedPath: $0.destination)
            })
            try fm.createDirectory(at: folder(batch.id), withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            try save(batch)
            for index in batch.entries.indices {
                let item = batch.entries[index]
                let source = URL(fileURLWithPath: item.original), destination = payload(batch.id, item)
                do {
                    try Task.checkCancellation()
                    let identity = try Organizer.check(layout, from: source, to: destination, owners: owners)
                    guard identity == item.identity else { throw ShelfError("预览后源插件发生变化") }
                    try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try move(source, destination, finder: false)
                    batch.entries[index].state = .organized
                } catch {
                    batch.entries[index].state = .failed
                    batch.entries[index].note = error.localizedDescription
                }
                try save(batch)
            }
            return batch
        }
    }

    private func verifyTree(_ root: URL, receipt: String, owners: (String) throws -> Set<String>) throws {
        func check(_ url: URL) throws {
            try Task.checkCancellation()
            let found = try owners(url.path)
            guard found == [receipt] else {
                throw ShelfError("保留共享、未登记或归属变化的项目：" + url.path + "  " + found.sorted().joined(separator: ", "))
            }
        }
        try check(root)
        guard try Identity.read(root.path).isDirectory else { return }
        var failure: Error?
        guard let walk = fm.enumerator(at: root, includingPropertiesForKeys: nil, errorHandler: { _, error in
            failure = error; return false
        }) else { throw ShelfError("无法核对目录内容") }
        for case let url as URL in walk {
            try check(url)
            if try Identity.read(url.path).isLink { walk.skipDescendants() }
        }
        if let failure { throw failure }
    }
    public func finish(_ id: UUID, entries: Set<UUID>, trash: Bool, finder: Bool = false) throws -> Batch {
        try lock {
            var batch = try load(id)
            for i in batch.entries.indices where entries.contains(batch.entries[i].id) {
                let state = batch.entries[i].state
                guard state == .stored || (!trash && state == .organized) else { continue }
                let item = batch.entries[i], source = payload(id, item)
                do {
                    try plainAncestors(source)
                    guard try Identity.read(source.path).sameObject(item.identity) else { throw ShelfError("暂存项目身份已变化") }
                    if trash {
                        var trashURL: NSURL?
                        try fm.trashItem(at: source, resultingItemURL: &trashURL)
                        batch.entries[i].trashPath = trashURL?.path
                        batch.entries[i].state = .trashed
                    } else {
                        let dest = URL(fileURLWithPath: item.original)
                        try plainAncestors(dest)
                        try move(source, dest, finder: finder && !item.identity.isLink)
                        batch.entries[i].state = .restored
                    }
                    batch.entries[i].note = ""
                } catch let error as POSIXError where !trash && error.code == .EEXIST {
                    batch.entries[i].note = "原位置已有同名项目。移开该项目后，可再次恢复。"
                } catch let error as POSIXError where !trash && (error.code == .ENOENT || error.code == .ENOTDIR) {
                    let folder = URL(fileURLWithPath: item.original).deletingLastPathComponent().path
                    let folderAvailable = (try? Identity.read(folder).isDirectory) == true
                    batch.entries[i].note = folderAvailable ? error.localizedDescription
                        : "原位置的文件夹不可用。恢复以下文件夹后再试。\n" + folder
                } catch { batch.entries[i].note = error.localizedDescription }
                try save(batch)
            }
            return batch
        }
    }
}

extension Receipts {
    public func ownership(of path: String) throws -> Set<String> { try owners(path) }
}
