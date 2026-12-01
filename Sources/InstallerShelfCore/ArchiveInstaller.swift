import Foundation

enum CompressedInstallerFormat: String {
    case zip, rar, sevenZip = "7z"

    func find(in directory: DiskDirectory, name: String, info: DiskInfo) -> ArchiveInstallerMatch? {
        switch self {
        case .zip:
            return ZipInstaller.find(in: directory, name: name, info: info)
        case .rar, .sevenZip:
            return NativeArchiveInstaller.find(in: directory, name: name, info: info, format: self)
        }
    }
}

struct ArchiveInstallerMatch {
    let path: String
    let depth: Int

    private static let fileSuffixes: Set<String> = ["dmg", "pkg", "mpkg"]
    private static let bundleSuffixes: Set<String> = ["app", "pkg", "mpkg"]

    static func find(in name: String) -> Self? {
        let relative = name.hasPrefix("./") ? name.dropFirst(2) : name[...]
        guard !relative.hasSuffix("/"), !relative.contains("\\"), !relative.utf8.contains(0) else { return nil }
        let components = relative.split(separator: "/", omittingEmptySubsequences: false)
        guard let last = components.last,
              components.allSatisfy({ !$0.isEmpty && !$0.hasPrefix(".") && $0 != "__MACOSX" }) else { return nil }

        if fileSuffixes.contains(extensionOf(last)) {
            return Self(path: String(relative), depth: components.count - 1)
        }
        if components.count >= 3, last == "Info.plist", components[components.count - 2] == "Contents" {
            let bundlePath = components.dropLast(2)
            if let bundle = bundlePath.last, bundleSuffixes.contains(extensionOf(bundle)) {
                return Self(path: bundlePath.joined(separator: "/"), depth: bundlePath.count - 1)
            }
        }
        return nil
    }

    private static func extensionOf(_ name: Substring) -> String { (String(name) as NSString).pathExtension.lowercased() }
}
