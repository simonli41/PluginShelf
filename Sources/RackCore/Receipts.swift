import Foundation

public struct Receipt: Identifiable, Hashable, Sendable {
    public let id: String
    public let version: String
    public let date: Date?
    public let base: String
    public let plugins: [String]

    package func matchesSearch(_ query: String) -> Bool {
        query.isEmpty || id.localizedCaseInsensitiveContains(query) || plugins.contains { path in
            (path as NSString).lastPathComponent.localizedStandardContains(query)
        }
    }
}

public enum Role: String, Codable, Sendable {
    case plugin = "插件", companion = "独立程序", support = "关联文件", preference = "用户偏好", emptyDirectory = "空目录"
}
public struct Candidate: Identifiable, Sendable {
    public var id: String { path }
    public let path: String
    public let role: Role
    public let receipt: String?
    let identity: Identity
    public init(_ path: String, role: Role = .plugin, receipt: String? = nil) throws {
        self.path = path; self.role = role; self.receipt = receipt
        identity = try Identity.read(path)
    }
}

public struct PackageDetails: Sendable {
    public var candidates: [Candidate] = []
    public var retained: [String] = []
    public var files: [String] = []
    public init() {}
}

public struct Receipts: Sendable {
    private let run: @Sendable ([String]) throws -> Data
    public init() { run = { try Self.command($0) } }
    init(query: @escaping @Sendable ([String]) throws -> Data) { run = query }
    private static func command(_ arguments: [String]) throws -> Data {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/pkgutil")
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw ShelfError("pkgutil 查询失败：" + arguments.joined(separator: " ")) }
        return data
    }
    private func dictionary(_ args: [String]) throws -> [String: Any] {
        guard let info = try PropertyListSerialization.propertyList(from: run(args), format: nil) as? [String: Any] else {
            throw ShelfError("收据格式无法识别")
        }
        return info
    }
    func owners(_ path: String) throws -> Set<String> {
        let info = try dictionary(["--file-info-plist", path])
        guard let records = info["path-info"] as? [[String: Any]], info["path"] as? String == path,
              records.allSatisfy({ $0["pkgid"] is String }) else { throw ShelfError("无法核实归属：" + path) }
        return Set(records.compactMap { $0["pkgid"] as? String })
    }
    static func paths(_ data: Data, base: String) throws -> [String] {
        guard base.hasPrefix("/"), let list = String(data: data, encoding: .utf8) else { throw ShelfError("无法解析收据路径") }
        guard !base.split(separator: "/").contains("..") else { throw ShelfError("收据安装位置无效") }
        let root = "/" + base.split(separator: "/").filter { $0 != "." }.joined(separator: "/")
        return try list.split(separator: "\n").compactMap { entry in
            guard !entry.hasPrefix("/"), !entry.split(separator: "/").contains("..") else { throw ShelfError("收据包含异常相对路径") }
            let relative = entry.split(separator: "/").filter { $0 != "." }.joined(separator: "/")
            if relative.isEmpty { return root }
            return (root == "/" ? "" : root) + "/" + relative
        }
    }
    private func paths(for id: String, base: String) throws -> [String] {
        try Self.paths(run(["--files", id]), base: base)
    }
    public func discover(_ layout: Layout, progress: @Sendable (Int, Int) -> Void) throws -> ([Receipt], [String]) {
        guard let all = try PropertyListSerialization.propertyList(from: run(["--pkgs-plist"]), format: nil) as? [String] else {
            throw ShelfError("无法读取安装收据数据库")
        }
        let ids = all.filter { !$0.lowercased().hasPrefix("com.apple.") && !$0.hasPrefix("-") }.sorted()
        let progressStep = max(1, (ids.count + 19) / 20)
        let extensions = Format.allCases.map { "." + $0.suffix }
        var result: [Receipt] = [], warnings: [String] = []
        for (index, id) in ids.enumerated() {
            try Task.checkCancellation()
            if index.isMultiple(of: progressStep) { progress(index, ids.count) }
            do {
                let meta = try dictionary(["--pkg-info-plist", id])
                guard let location = meta["install-location"] as? String, meta["volume"] as? String == "/" else { continue }
                let base = location.hasPrefix("/") ? location : "/" + location
                let raw = try run(["--files", id])
                // Discard non-audio receipts before allocating URLs for their payloads.
                let lowerBase = base.lowercased()
                guard let body = String(data: raw, encoding: .utf8),
                      extensions.contains(where: { body.range(of: $0, options: .caseInsensitive) != nil ||
                          lowerBase.contains($0) }) else { continue }
                let roots = Set(try Self.paths(raw, base: base).compactMap { path in
                    bundleRoot(path, layout: layout, allowApps: false)
                })
                if !roots.isEmpty {
                    result.append(Receipt(id: id, version: meta["pkg-version"] as? String ?? "—",
                        date: (meta["install-time"] as? Double).map(Date.init(timeIntervalSince1970:)), base: base, plugins: roots.sorted()))
                }
            } catch { warnings.append(id + " · " + error.localizedDescription) }
        }
        progress(ids.count, ids.count)
        return (result, warnings)
    }
    static func validPreferenceID(_ id: String) -> Bool {
        !id.lowercased().hasPrefix("com.apple.") && id.contains(".") && !id.hasPrefix(".") &&
        id.range(of: "^[A-Za-z0-9_-]+(\\.[A-Za-z0-9_-]+)+$", options: .regularExpression) != nil
    }
    static func insideForeignBundle(_ path: String) -> Bool {
        let markers = ["app", "framework", "bundle", "appex", "plugin", "kext"] + Format.allCases.map(\.suffix)
        return URL(fileURLWithPath: path).deletingLastPathComponent().pathComponents.contains {
            markers.contains(($0 as NSString).pathExtension.lowercased())
        }
    }
    public func details(_ receipt: Receipt, layout: Layout) throws -> PackageDetails {
        var result = PackageDetails(), seen = Set<String>()
        let list = try paths(for: receipt.id, base: receipt.base)
        result.files = list
        for path in list {
            let root = bundleRoot(path, layout: layout, allowApps: true)
            let key = root ?? path
            guard seen.insert(key).inserted else { continue }
            do {
                try plainAncestors(URL(fileURLWithPath: key))
                let node = try Identity.read(key)
                let role: Role
                if layout.format(at: key) != nil { role = .plugin }
                else if layout.standalone(key) { role = .companion }
                else if node.isDirectory && layout.supportFile(key) && !Self.insideForeignBundle(key) &&
                        URL(fileURLWithPath: key).pathExtension.isEmpty &&
                        (try? FileManager.default.contentsOfDirectory(atPath: key).isEmpty) == true { role = .emptyDirectory }
                else if node.isFile && layout.supportFile(key) && !Self.insideForeignBundle(key) { role = .support }
                else { result.retained.append("保留目录或范围外项目  " + key); continue }
                result.candidates.append(try Candidate(key, role: role, receipt: receipt.id))
            } catch { result.retained.append("缺失或不可访问  " + key) }
        }
        let rootPaths = Set(receipt.plugins)
        let installed = scan(layout).plugins
        let identifiers = Set(installed.filter { rootPaths.contains($0.path) }.map(\.bundleID))
        for id in identifiers where Self.validPreferenceID(id) {
            let file = layout.libraries[0].appendingPathComponent("Preferences/" + id + ".plist")
            guard !seen.contains(file.path), let node = try? Identity.read(file.path), node.isFile else { continue }
            if installed.contains(where: { $0.bundleID == id && !rootPaths.contains($0.path) }) {
                result.retained.append("其他在装插件使用此偏好标识  " + file.path)
            } else {
                result.candidates.append(try Candidate(file.path, role: .preference, receipt: receipt.id))
            }
        }
        result.candidates.sort { $0.path < $1.path }
        return result
    }
}

// Return the outermost unit, including receipts that only mention a bundle's children.
private func bundleRoot(_ path: String, layout: Layout, allowApps: Bool) -> String? {
    let ext = Format.allCases.map { "." + $0.suffix }
    let components = path.split(separator: "/")
    guard let end = components.indices.first(where: { idx in
        let component = components[idx].lowercased()
        return ext.contains(where: component.hasSuffix) || (allowApps && component.hasSuffix(".app"))
    }) else { return nil }
    let candidate = "/" + components[...end].joined(separator: "/")
    return layout.format(at: candidate) != nil || (allowApps && layout.standalone(candidate)) ? candidate : nil
}


extension Candidate {
    func accepts(_ owners: Set<String>) -> Bool {
        guard let receipt else { return true }
        return owners == [receipt] || (role == .preference && owners.isEmpty)
    }
}
