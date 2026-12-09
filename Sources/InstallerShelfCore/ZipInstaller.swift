import Foundation

struct ZipInstaller {
    private struct Directory {
        let offset: UInt64
        let size: UInt64
        let count: UInt64
        let endRecordOffset: UInt64
    }

    private static let endSize = 22
    private static let entrySize = 46
    private static let maxDirectorySize: UInt64 = 4 * 1_024 * 1_024

    static func find(in directory: DiskDirectory, name: String, info: DiskInfo) -> ArchiveInstallerMatch? {
        var best: ArchiveInstallerMatch?
        let complete = visit(in: directory, name: name, info: info) { path, _, _ in
            if best?.depth != 0, let match = ArchiveInstallerMatch.find(in: path),
               best.map({ match.depth < $0.depth }) ?? true { best = match }
        }
        return complete ? best : nil
    }

    static func visit(in directory: DiskDirectory, name: String, info: DiskInfo,
                      member: (String, Int64, Bool) -> Void) -> Bool {
        guard info.size >= endSize, let file = try? directory.openRegularFile(name, matching: info) else { return false }
        return (try? ZipInstaller(file: file, size: UInt64(info.size)).visitMembers(member)) == true
    }

    private let file: FileHandle
    private let size: UInt64

    private func visitMembers(_ member: (String, Int64, Bool) -> Void) throws -> Bool {
        // APPNOTE 4.3.12–4.3.16. Read a bounded central directory without opening its members.
        guard let directory = try centralDirectory(),
              directory.offset <= directory.endRecordOffset,
              directory.size <= directory.endRecordOffset - directory.offset,
              directory.size <= Self.maxDirectorySize,
              directory.count > 0, directory.count <= directory.size / UInt64(Self.entrySize),
              let entries = try read(at: directory.offset, count: Int(directory.size)) else { return false }
        var offset = 0
        for _ in 0..<directory.count {
            guard !Task.isCancelled, offset + Self.entrySize <= entries.count,
                  entries.u32(offset) == 0x02014b50 else { return false }

            let nameLength = Int(entries.u16(offset + 28))
            let nameStart = offset + Self.entrySize
            let nameEnd = nameStart + nameLength
            let next = nameEnd + Int(entries.u16(offset + 30)) + Int(entries.u16(offset + 32))
            guard next <= entries.count else { return false }

            let flags = entries.u16(offset + 8)
            let attributes = entries.u32(offset + 38)
            let fileType = (attributes >> 16) & 0xf000
            if entries.u32(offset + 24) > 0, entries.u16(offset + 34) == 0,
               flags & (1 << 13) == 0, attributes & 0x10 == 0,
               fileType == 0 || fileType == 0x8000 {
                let name = String(decoding: entries[nameStart..<nameEnd], as: UTF8.self)
                member(name, Int64(entries.u32(offset + 24)), flags & 1 != 0)
            }
            offset = next
        }
        return true
    }

    private func centralDirectory() throws -> Directory? {
        let tailSize = Int(min(size, UInt64(Self.endSize) + UInt64(UInt16.max)))
        let tailStart = size - UInt64(tailSize)
        guard let tail = try read(at: tailStart, count: tailSize),
              let end = stride(from: tailSize - Self.endSize, through: 0, by: -1).first(where: {
                  tail.u32($0) == 0x06054b50 && $0 + Self.endSize + Int(tail.u16($0 + 20)) == tailSize
              }), tail.u16(end + 4) == 0, tail.u16(end + 6) == 0 else { return nil }

        let count = tail.u16(end + 10)
        let length = tail.u32(end + 12)
        let offset = tail.u32(end + 16)
        let endRecordOffset = tailStart + UInt64(end)
        if count == .max || length == .max || offset == .max {
            return try zip64Directory(before: endRecordOffset)
        }
        guard count == tail.u16(end + 8) else { return nil }
        return Directory(offset: UInt64(offset), size: UInt64(length), count: UInt64(count), endRecordOffset: endRecordOffset)
    }

    private func zip64Directory(before endRecord: UInt64) throws -> Directory? {
        guard endRecord >= 20 else { return nil }
        let locatorOffset = endRecord - 20
        guard let locator = try read(at: locatorOffset, count: 20),
              locator.u32(0) == 0x07064b50, locator.u32(4) == 0, locator.u32(16) == 1 else { return nil }
        let recordOffset = locator.u64(8)
        guard recordOffset <= locatorOffset, locatorOffset - recordOffset >= 56,
              let record = try read(at: recordOffset, count: 56),
              record.u32(0) == 0x06064b50,
              record.u64(4) == locatorOffset - recordOffset - 12,
              record.u32(16) == 0, record.u32(20) == 0, record.u64(24) == record.u64(32) else { return nil }
        return Directory(offset: record.u64(48), size: record.u64(40), count: record.u64(32), endRecordOffset: recordOffset)
    }

    private func read(at offset: UInt64, count: Int) throws -> Data? {
        guard offset <= size, UInt64(count) <= size - offset else { return nil }
        try file.seek(toOffset: offset)
        guard let data = try file.read(upToCount: count), data.count == count else { return nil }
        return data
    }
}

private extension Data {
    func u16(_ offset: Int) -> UInt16 { littleEndian(at: offset) }
    func u32(_ offset: Int) -> UInt32 { littleEndian(at: offset) }
    func u64(_ offset: Int) -> UInt64 { littleEndian(at: offset) }

    func littleEndian<T: FixedWidthInteger>(at offset: Int) -> T {
        T(littleEndian: withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: T.self) })
    }
}
