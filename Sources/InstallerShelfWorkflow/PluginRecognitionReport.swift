import Combine
import Foundation
import InstallerShelfCore

@MainActor
public final class PluginRecognitionReport: ObservableObject, Identifiable {
    public enum Phase: Equatable {
        case preparing, scanning, stopping, stopped, complete, failed(String)
    }

    public struct Entry: Identifiable {
        public let url: URL
        public let item: InstallerItem
        public let page: ShelfPage
        public let inspection: AudioPluginInspection
        public var id: URL { url }
        public var canSelect: Bool {
            page == .inbox && !item.isRetained && (inspection.verdict == .confirmed || inspection.verdict == .possible)
        }
    }

    public let id = UUID()
    public static let resultOrder: [AudioPluginVerdict] = [.confirmed, .possible, .unknown, .notFound]
    @Published public internal(set) var phase: Phase = .preparing
    @Published public internal(set) var total = 0
    @Published public internal(set) var pendingDownloads = 0
    @Published public internal(set) var currentName = ""
    @Published public internal(set) var archiveWarning: String?
    @Published public private(set) var groups: [AudioPluginVerdict: [Entry]] = [:]
    public var completed: Int { groups.values.reduce(0) { $0 + $1.count } }
    public var isRunning: Bool { phase == .preparing || phase == .scanning || phase == .stopping }
    public var defaultGroup: AudioPluginVerdict {
        guard !isRunning else { return .confirmed }
        return Self.resultOrder.first { groups[$0]?.isEmpty == false } ?? .confirmed
    }

    func append(_ entry: Entry) {
        groups[entry.inspection.verdict, default: []].append(entry)
    }
}
