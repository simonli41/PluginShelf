import Foundation
import Darwin

public struct ShelfError: LocalizedError {
    public let errorDescription: String?
    public init(_ message: String) { errorDescription = message }
}

public enum Format: String, CaseIterable, Codable, Sendable {
    case au = "AU", vst2 = "VST2", vst3 = "VST3", aax = "AAX", clap = "CLAP", rtas = "RTAS"
    public var suffix: String {
        switch self {
        case .au: return "component"
        case .aax: return "aaxplugin"
        case .rtas: return "dpm"
        default: return self == .vst2 ? "vst" : rawValue.lowercased()
        }
    }
    var directory: String {
        switch self {
        case .au: return "Audio/Plug-Ins/Components"
        case .vst2: return "Audio/Plug-Ins/VST"
        case .vst3: return "Audio/Plug-Ins/VST3"
        case .clap: return "Audio/Plug-Ins/CLAP"
        case .aax: return "Application Support/Avid/Audio/Plug-Ins"
        case .rtas: return "Application Support/Digidesign/Plug-Ins"
        }
    }
}

public struct Identity: Codable, Equatable, Sendable {
    let device: Int32
    let inode: UInt64
    let seconds: Int
    let nanos: Int
    let mode: UInt16
    static func read(_ path: String) throws -> Self {
        var s = stat()
        guard lstat(path, &s) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        return Self(device: s.st_dev, inode: s.st_ino, seconds: s.st_mtimespec.tv_sec,
                    nanos: s.st_mtimespec.tv_nsec, mode: s.st_mode)
    }
    var isLink: Bool { mode & S_IFMT == S_IFLNK }
    var isDirectory: Bool { mode & S_IFMT == S_IFDIR }
    var isFile: Bool { mode & S_IFMT == S_IFREG }
    func sameObject(_ other: Self) -> Bool { device == other.device && inode == other.inode }
}

public struct Plugin: Identifiable, Codable, Hashable, Sendable {
    public static let unknownVersion = "—"
    public var id: String { path }
    public let path: String
    public let name: String
    public let format: Format
    public let scope: String
    public let version: String
    public let bundleID: String
    public let modified: Date
    public let link: Bool
    public var metadata: CatalogMetadata?
}

public struct Layout: Sendable {
    public let libraries: [URL]
    public let applications: URL
    public let store: URL
    public init(user: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library"),
                system: URL = URL(fileURLWithPath: "/Library"),
                applications: URL = URL(fileURLWithPath: "/Applications"), store: URL? = nil) {
        self.libraries = [user, system]
        self.applications = applications
        self.store = store ?? libraries[0].appendingPathComponent("Application Support/PluginShelf")
    }
    public func root(_ format: Format, user: Bool) -> URL {
        libraries[user ? 0 : 1].appendingPathComponent(format.directory)
    }
    func format(at path: String) -> Format? {
        Format.allCases.first { format in
            path.lowercased().hasSuffix("." + format.suffix) && libraries.contains {
                below(path, $0.appendingPathComponent(format.directory).path)
            }
        }
    }
    func supportFile(_ path: String) -> Bool {
        let protected = Format.allCases.flatMap { [root($0, user: true).path, root($0, user: false).path] }
        guard !protected.contains(where: { $0 == path || below($0, path) }) else { return false }
        return libraries.contains { lib in
            ["Audio/Presets", "Audio/Impulse Responses", "Audio/Sounds", "Application Support", "Preferences", "Documentation"].contains {
                below(path, lib.appendingPathComponent($0).path)
            }
        } && !below(path, store.path) && path != store.path
    }
    func standalone(_ path: String) -> Bool {
        below(path, applications.path) && path.lowercased().hasSuffix(".app")
    }
}

func below(_ path: String, _ directory: String) -> Bool { path.hasPrefix(directory + "/") }

func plainAncestors(_ url: URL) throws {
    var parent = url.deletingLastPathComponent()
    while parent.path != "/" && !parent.path.isEmpty {
        if let node = try? Identity.read(parent.path), node.isLink {
            throw ShelfError("上级目录是符号链接：" + parent.path)
        }
        parent.deleteLastPathComponent()
    }
}

public struct Inventory: Sendable {
    public var plugins: [Plugin] = []
    public var warnings: [String] = []
    public init() {}
}

public func scan(_ layout: Layout) -> Inventory {
    var result = Inventory()
    let fm = FileManager.default
    for user in [true, false] {
        for format in Format.allCases {
            let root = layout.root(format, user: user)
            do {
                try plainAncestors(root)
                let identity = try Identity.read(root.path)
                guard identity.isDirectory else { throw ShelfError("目录不是普通文件夹：" + root.path) }
            } catch let e as POSIXError where e.code == .ENOENT { continue }
            catch { result.warnings.append(root.path + " · " + error.localizedDescription); continue }
            guard let walker = fm.enumerator(at: root, includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles], errorHandler: { url, error in
                    result.warnings.append(url.path + " · " + error.localizedDescription); return true
                }) else { result.warnings.append("未能读取 " + root.path); continue }
            let rootDepth = root.pathComponents.count
            for case let url as URL in walker {
                guard let node = try? Identity.read(url.path) else { continue }
                let ext = url.pathExtension.lowercased()
                guard ext == format.suffix else {
                    if node.isLink || ["app", "bundle", "framework"].contains(ext) { walker.skipDescendants() }
                    continue
                }
                walker.skipDescendants()
                guard node.isDirectory || node.isFile || node.isLink else { continue }
                let info = node.isDirectory ? (plist(url.appendingPathComponent("Contents/Info.plist")) ?? [:]) : [:]
                let module = node.isDirectory && format == .vst3 ? (vstModule(url) ?? [:]) : [:]
                let name = url.deletingPathExtension().lastPathComponent
                let created = try? url.resourceValues(forKeys: [.creationDateKey]).creationDate
                let parentFolders = url.pathComponents.dropFirst(rootDepth).dropLast()
                let metadata = CatalogMetadata(name: name, format: format, info: info, module: module,
                                               fileCreated: created, parentFolders: parentFolders)
                let version = clean(info["CFBundleShortVersionString"] as? String)
                    ?? clean(info["CFBundleVersion"] as? String)
                    ?? clean(module["Version"] as? String) ?? Plugin.unknownVersion
                result.plugins.append(Plugin(path: url.path, name: name,
                    format: format, scope: user ? "当前用户" : "全机",
                    version: version,
                    bundleID: info["CFBundleIdentifier"] as? String ?? "",
                    modified: Date(timeIntervalSince1970: Double(node.seconds) + Double(node.nanos) / 1e9), link: node.isLink, metadata: metadata))
            }
        }
    }
    result.plugins.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending ||
        ($0.name == $1.name && $0.path < $1.path) }
    return result
}

private func metadataFile(_ url: URL) -> Data? {
    var info = stat()
    guard (try? plainAncestors(url)) != nil, lstat(url.path, &info) == 0,
          info.st_mode & S_IFMT == S_IFREG, info.st_size <= 4 * 1024 * 1024 else { return nil }
    return try? Data(contentsOf: url)
}
func plist(_ url: URL) -> [String: Any]? {
    guard let data = metadataFile(url) else { return nil }
    return (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any]
}
func vstModule(_ url: URL) -> [String: Any]? {
    for suffix in ["Contents/Resources/moduleinfo.json", "Contents/moduleinfo.json"] {
        guard let data = metadataFile(url.appendingPathComponent(suffix)) else { continue }
        if let value = (try? JSONSerialization.jsonObject(with: data, options: .json5Allowed)) as? [String: Any] {
            return value
        }
    }
    return nil
}

public struct Snapshot: Codable, Sendable {
    public struct Change: Identifiable, Sendable {
        public enum Kind: Sendable {
            case added, removed, modified(from: String, to: String)
        }

        public enum Field: String, Sendable {
            case name = "名称", format = "格式", scope = "安装位置", version = "版本"
            case bundleID = "Bundle ID", modified = "修改时间", link = "符号链接"
        }

        public let path: String
        public let kind: Kind
        public let fields: [Field]
        public var id: String { path }

        fileprivate var summary: String {
            switch kind {
            case .added: return "＋ 新增  " + path
            case .removed: return "− 移除  " + path
            case .modified(let from, let to): return "≈ 变更  " + path + "  (" + from + " → " + to + ")"
            }
        }
    }

    public let date: Date
    public let plugins: [Plugin]
    public init(_ plugins: [Plugin]) { date = Date(); self.plugins = plugins }
    public func changes(from old: Snapshot) -> [String] {
        changeEntries(from: old).map(\.summary)
    }

    public func changeEntries(from old: Snapshot) -> [Change] {
        let before = old.pluginsByPath
        let after = pluginsByPath
        var changes = before.compactMap { path, previous -> Change? in
            guard let current = after[path] else { return Change(path: path, kind: .removed, fields: []) }
            var fields: [Change.Field] = []
            if previous.name != current.name { fields.append(.name) }
            if previous.format != current.format { fields.append(.format) }
            if previous.scope != current.scope { fields.append(.scope) }
            if previous.version != current.version { fields.append(.version) }
            if previous.bundleID != current.bundleID { fields.append(.bundleID) }
            if previous.modified != current.modified { fields.append(.modified) }
            if previous.link != current.link { fields.append(.link) }
            guard !fields.isEmpty else { return nil }
            return Change(path: path, kind: .modified(from: previous.version, to: current.version), fields: fields)
        }
        for path in after.keys where before[path] == nil {
            changes.append(Change(path: path, kind: .added, fields: []))
        }
        changes.sort { $0.path < $1.path }
        return changes
    }

    private var pluginsByPath: [String: Plugin] {
        Dictionary(plugins.map { ($0.path, $0) }, uniquingKeysWith: { current, next in
            current.modified > next.modified ? current : next
        })
    }
}

public func installLocal(_ source: URL, layout: Layout) throws -> URL {
    let fm = FileManager.default
    guard let format = Format.allCases.first(where: { $0.suffix == source.pathExtension.lowercased() }),
          try Identity.read(source.path).isDirectory,
          let info = plist(source.appendingPathComponent("Contents/Info.plist")),
          let exe = info["CFBundleExecutable"] as? String, !exe.isEmpty, !exe.contains("/"),
          fm.isExecutableFile(atPath: source.appendingPathComponent("Contents/MacOS").appendingPathComponent(exe).path)
    else { throw ShelfError("请选择带有 Info.plist 和可执行文件的独立插件包") }
    let root = layout.root(format, user: true)
    let dest = root.appendingPathComponent(source.lastPathComponent)
    try plainAncestors(dest)
    let canonical = source.resolvingSymlinksInPath().standardizedFileURL.path
    guard !below(root.path, canonical), root.path != canonical else { throw ShelfError("来源目录包含安装目标") }
    try fm.createDirectory(at: root, withIntermediateDirectories: true)
    let conflict = ShelfError("安装位置已有同名插件。\n" + dest.path)
    do {
        _ = try Identity.read(dest.path)
        throw conflict
    } catch let error as POSIXError where error.code == .ENOENT { }

    let temp = root.appendingPathComponent(".pluginshelf-" + UUID().uuidString)
    defer { try? fm.removeItem(at: temp) }
    try fm.copyItem(at: source, to: temp)
    guard renamex_np(temp.path, dest.path, UInt32(RENAME_EXCL)) == 0 else {
        let code = errno
        if code == EEXIST { throw conflict }
        throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
    }
    return dest
}
