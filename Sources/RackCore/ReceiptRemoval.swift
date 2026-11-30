import Foundation

extension Receipts {
    public func checkForget(_ receipt: Receipt, layout: Layout) throws {
        guard !receipt.id.hasPrefix("-"), !receipt.id.lowercased().hasPrefix("com.apple."), !receipt.plugins.isEmpty else {
            throw ShelfError("仅支持已识别的第三方音频收据")
        }
        let details = try self.details(receipt, layout: layout)
        let recorded = Set(details.files)
        let batches = try Vault(layout).history()
        if batches.flatMap(\.entries).contains(where: {
            ($0.receipt == receipt.id || recorded.contains($0.original) || receipt.plugins.contains($0.original)) &&
                [.stored, .missing, .planned].contains($0.state)
        }) { throw ShelfError("恢复区仍有这个安装包的项目。请先恢复或移至废纸篓，并处理待核查记录。") }
        for path in receipt.plugins {
            if try existsForReceipt(path) { throw ShelfError("插件仍然在磁盘上：" + path) }
        }
        for path in details.files {
            try Task.checkCancellation()
            guard try existsForReceipt(path) else { continue }
            let node = try Identity.read(path)
            if node.isDirectory { continue }
            let owners = try ownership(of: path)
            if owners.subtracting([receipt.id]).isEmpty || !owners.contains(receipt.id) {
                throw ShelfError("仍有独占或归属不明的安装文件：" + path)
            }
        }
    }
    private func existsForReceipt(_ path: String) throws -> Bool {
        do { _ = try Identity.read(path); return true }
        catch let error as POSIXError where error.code == .ENOENT || error.code == .ENOTDIR { return false }
    }
    public func forget(_ receipt: Receipt, layout: Layout) throws {
        try checkForget(receipt, layout: layout)
        let task = Process(), errors = Pipe()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        task.arguments = ["-e", """
        on run argv
            do shell script "/usr/sbin/pkgutil --forget " & quoted form of (item 1 of argv) with administrator privileges
        end run
        """, receipt.id]
        task.standardOutput = FileHandle.nullDevice; task.standardError = errors
        try task.run()
        let data = errors.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        guard task.terminationStatus == 0 else { throw ShelfError(String(decoding: data, as: UTF8.self)) }
    }
}
