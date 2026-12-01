import Foundation

public enum AudioPluginVerdict: String, Sendable {
    case confirmed = "包含音频插件"
    case possible = "疑似音频插件"
    case notFound = "未发现音频插件"
    case unknown = "待判断"
}

public struct AudioPluginInspection: Equatable, Sendable {
    public let verdict: AudioPluginVerdict
    public let formats: [String]
    public let evidence: [String]
    public internal(set) var hasEmbeddedDiskImage = false

    public static func initial(for item: InstallerItem) -> Self {
        let message = item.isDiskImage ? "可只读检查映像中的插件和安装包。" : "等待读取安装内容。"
        return AudioEvidence().result(for: item.name, incomplete: message)
    }
}

public extension InstallerItem {
    var isDiskImage: Bool { kind == .diskImage || format == "ISO" }
}

struct AudioEvidence {
    private var paths: [String: String] = [:]
    private var hints: Set<String> = []
    var incomplete: String?

    private static let formats = ["vst": "VST2", "vst3": "VST3", "aaxplugin": "AAX", "clap": "CLAP", "dpm": "RTAS"]

    static func isLoosePlugin(named name: String, in directory: DiskDirectory) -> Bool {
        let suffix = (name as NSString).pathExtension.lowercased()
        guard formats[suffix] != nil || suffix == "component" || suffix == "appex",
              let contents = try? directory.child(name).child("Contents") else { return false }
        if let plist = try? contents.info("Info.plist"), plist.isRegular, plist.size > 0 {
            if formats[suffix] != nil { return true }
            guard plist.size <= 512 * 1024, let file = try? contents.openRegularFile("Info.plist", matching: plist),
                  let data = try? file.read(upToCount: 512 * 1024) else { return false }
            var evidence = AudioEvidence()
            evidence.manifest(data, bundle: name, displayPath: name)
            return !evidence.paths.isEmpty
        }
        guard formats[suffix] != nil, let binaries = try? contents.child("MacOS"),
              let names = try? binaries.names(limit: 64) else { return false }
        return names.contains { name in
            guard let binary = try? binaries.info(name) else { return false }
            return binary.isRegular && binary.size > 0
        }
    }

    static func components(_ path: String) -> [String]? {
        let relative = path.hasPrefix("./") ? String(path.dropFirst(2)) : path
        let parts = relative.components(separatedBy: "/")
        guard !parts.isEmpty, !relative.contains("\\"), relative.rangeOfCharacter(from: .controlCharacters) == nil,
              parts.allSatisfy({ !$0.isEmpty && !$0.hasPrefix(".") && $0 != "__MACOSX" }) else { return nil }
        return parts
    }

    mutating func record(_ format: String, _ path: String) {
        if paths[format] == nil { paths[format] = path }
    }

    mutating func hint(from name: String) {
        let label = (name as NSString).deletingPathExtension.lowercased()
        let words = Set(label.components(separatedBy: CharacterSet.alphanumerics.inverted))
        let markers = ["vst": "VST2", "vst2": "VST2", "vst3": "VST3", "aax": "AAX", "aaxplugin": "AAX",
                       "clap": "CLAP", "rtas": "RTAS", "auv3": "AUv3", "auv2": "AU", "au": "AU"]
        for (marker, format) in markers where words.contains(marker) { hints.insert(format) }
        if label.contains("audio unit") || label.contains("audiounit") { hints.insert("AU") }
        if label.contains("音频插件") || ((words.contains("audio") || words.contains("fx")) &&
            (words.contains("plugin") || label.contains("plug-in"))) { hints.insert("音频插件") }
    }

    // A bundle's manifest or executable is stronger evidence than a directory name in a manual or preset pack.
    @discardableResult
    mutating func member(_ parts: [String], source: String) -> String? {
        let lower = parts.map { $0.lowercased() }
        for (index, name) in lower.enumerated() {
            let ext = (name as NSString).pathExtension
            guard Self.formats[ext] != nil || ext == "component" || ext == "appex" else { continue }
            let tail = lower.dropFirst(index + 1)
            guard tail.elementsEqual(["contents", "info.plist"]) ||
                    (tail.count == 3 && tail.starts(with: ["contents", "macos"])) else { continue }
            let bundle = parts.prefix(index + 1).joined(separator: "/")
            let evidence = source + bundle
            if let format = Self.formats[ext] {
                record(format, evidence)
            } else if ext == "component" {
                let parent = lower.prefix(index).joined(separator: "/")
                if ("/" + parent).hasSuffix("/audio/plug-ins/components") { record("AU", evidence) }
                else { return evidence }
            } else { return evidence }
        }
        return nil
    }

    mutating func manifest(_ data: Data, bundle: String, displayPath: String) {
        guard let info = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any] else {
            incomplete = incomplete ?? "部分插件描述文件无法读取。"
            return
        }
        if bundle.lowercased().hasSuffix(".appex"),
           let ext = info["NSExtension"] as? [String: Any],
           let point = ext["NSExtensionPointIdentifier"] as? String,
           ["com.apple.AudioUnit", "com.apple.AudioUnit-UI"].contains(point) {
            record("AUv3", displayPath)
        } else if bundle.lowercased().hasSuffix(".component"),
                  let units = info["AudioComponents"] as? [[String: Any]],
                  units.contains(where: { ($0["type"] as? String)?.count == 4 }) {
            record("AU", displayPath)
        }
    }

    mutating func unresolved(_ message: String) { incomplete = incomplete ?? message }

    func result(for name: String, incomplete override: String? = nil) -> AudioPluginInspection {
        let formats = paths.keys.sorted()
        if !formats.isEmpty {
            return AudioPluginInspection(verdict: .confirmed, formats: formats,
                evidence: formats.compactMap { paths[$0] } + (incomplete.map { [$0] } ?? []))
        }
        if let reason = override ?? incomplete {
            var all = self
            all.hint(from: name)
            let labels = all.hints.sorted()
            if !labels.isEmpty {
                return AudioPluginInspection(verdict: .possible, formats: labels,
                    evidence: ["文件名含有插件标记（" + labels.joined(separator: "、") + "）。", reason])
            }
            return AudioPluginInspection(verdict: .unknown, formats: [], evidence: [reason])
        }
        return AudioPluginInspection(verdict: .notFound, formats: [], evidence: ["已检查可读取的安装内容，未找到音频插件标记。"])
    }
}
