import Foundation

public enum InstallerKind: String, Sendable {
    case diskImage, package, folder, application, pluginBundle, compressed, other
}

public enum MatchReason: Equatable, Sendable {
    case fileExtension
    case containsInstaller(String, needsReview: Bool)
    case reviewArchive, reviewPluginBundle
    case existingArchiveItem

    public var needsReview: Bool {
        switch self {
        case .containsInstaller(_, let needsReview): return needsReview
        case .reviewArchive, .reviewPluginBundle: return true
        default: return false
        }
    }
}

public struct ShelfLocations: Sendable {
    public static let archiveName = "安装包归档"

    public let downloads: URL
    public let stateDirectory: URL
    var expectedFolderID: String?
    public var archive: URL { downloads.appendingPathComponent(Self.archiveName, isDirectory: true) }

    public init(downloads: URL, stateDirectory: URL) {
        self.downloads = downloads
        self.stateDirectory = stateDirectory
    }

    public static var standard: Self {
        let manager = FileManager.default
        let home = manager.homeDirectoryForCurrentUser
        let downloads = manager.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? home.appendingPathComponent("Downloads", isDirectory: true)
        let support = manager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? home.appendingPathComponent("Library/Application Support", isDirectory: true)
        return Self(downloads: downloads, stateDirectory: support.appendingPathComponent("InstallerShelf", isDirectory: true))
    }
}

public struct FileIdentity: Codable, Hashable, Sendable {
    let device: Int32
    let inode: UInt64
    let birthSeconds: Int
    let birthNanoseconds: Int
}

public struct InstallerItem: Identifiable, Sendable {
    public let name: String
    public let kind: InstallerKind
    public let reason: MatchReason
    public let isRetained: Bool
    public let origin: ArchiveOrigin?
    let disk: DiskInfo

    public var id: String { name }
    public var identity: FileIdentity { disk.identity }
    public var bytes: Int64? { disk.isRegular ? disk.size : nil }
    public var modified: Date { disk.modified }
    public var needsReview: Bool { reason.needsReview }
    public var format: String {
        if kind == .folder { return "文件夹" }
        let suffix = (name as NSString).pathExtension
        if suffix.lowercased() == "7z" { return "7z" }
        return suffix.isEmpty ? "文件" : suffix.uppercased()
    }
}

public struct ArchiveOrigin: Sendable {
    public let batchID: UUID
    public let entryID: UUID
    public let originalName: String
    public let date: Date
}

public struct ArchiveBatch: Identifiable, Codable, Sendable {
    public let id: UUID
    public let date: Date
    public internal(set) var entries: [ArchiveEntry]
}

public struct ArchiveEntry: Identifiable, Codable, Sendable {
    public let id: UUID
    public let originalName: String
    public let archivedName: String
    var identity: FileIdentity
    var status: Status

    public var isRestored: Bool { status == .restored }

    enum Status: String, Codable, Sendable {
        case filing, archived, restoring, restored
    }
}

public enum ArchiveAvailability: Sendable {
    case absent, available, unavailable(String)
}

public struct ShelfSnapshot: Sendable {
    public let downloads: [InstallerItem]
    public let archived: [InstallerItem]
    public let history: [ArchiveBatch]
    public let pendingDownloads: Int
    public let availability: ArchiveAvailability
    public let journalWarning: String?

    package var isArchiveMissing: Bool {
        guard case .absent = availability else { return false }
        return history.contains { batch in batch.entries.contains { !$0.isRestored } }
    }

    public func canRestore(_ entry: ArchiveEntry) -> Bool {
        !entry.isRestored && archived.contains { $0.origin?.entryID == entry.id }
    }

    package func restorableEntryIDs(in batch: ArchiveBatch) -> Set<UUID> {
        let requested = Set(batch.entries.lazy.filter { !$0.isRestored }.map(\.id))
        guard !requested.isEmpty else { return [] }
        var found: Set<UUID> = []
        for item in archived {
            guard let id = item.origin?.entryID, requested.contains(id) else { continue }
            found.insert(id)
            if found.count == requested.count { break }
        }
        return found
    }
}

public struct OperationIssue: Identifiable, Sendable {
    public let id = UUID()
    public let item: String
    public let message: String

    public init(item: String, message: String) {
        self.item = item
        self.message = message
    }
}

public struct OperationReport: Sendable {
    public internal(set) var count = 0
    public internal(set) var batchID: UUID?
    public internal(set) var issues: [OperationIssue] = []
}

enum ShelfError: LocalizedError {
    case unsafeDirectory
    case replacedFolder
    case invalidName
    case differentVolume
    case changed
    case occupied
    case journal(Error)

    var errorDescription: String? {
        switch self {
        case .unsafeDirectory: return "「安装包归档」需要是普通文件夹。请在 Finder 中检查该位置。"
        case .replacedFolder: return "此路径现在指向另一个文件夹。请重新选择要管理的目录。"
        case .invalidName: return "项目名称无法使用，请刷新后重试。"
        case .differentVolume: return "归档位置与管理目录位于不同的宗卷。"
        case .changed: return "项目已变化或移走，请刷新后重试。"
        case .occupied: return "目标位置已有同名项目。"
        case .journal(let error): return "无法读取或保存整理记录。\(error.localizedDescription)"
        }
    }
}
