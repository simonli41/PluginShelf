import CryptoKit
import Foundation
import Testing
@testable import RackCore

@Test(.enabled(if: ProcessInfo.processInfo.environment["PLUGIN_SHELF_RECEIPT_BENCH"] == "1"))
func performanceLiveReceiptDiscovery() async throws {
    let receipts = Receipts()
    let layout = Layout()
    var durations: [UInt64] = []
    var checksum: String?
    for index in 0..<5 {
        let began = DispatchTime.now().uptimeNanoseconds
        let (rows, warnings) = try await receipts.discover(layout) { _, _ in }
        let elapsed = DispatchTime.now().uptimeNanoseconds - began
        if index != 0 { durations.append(elapsed) }
        let signature = rows.map { row in
            [row.id, row.version, row.date?.timeIntervalSince1970.description ?? "", row.base, row.plugins.joined(separator: "\n")]
                .joined(separator: "\0")
        }.joined(separator: "\u{1f}")
        let result = SHA256.hash(data: Data((signature + warnings.joined(separator: "\n")).utf8))
            .map { String(format: "%02x", $0) }.joined()
        if let checksum { try #require(checksum == result, "System receipts changed during the benchmark.") }
        else { checksum = result }
        print("RECEIPT_SAMPLE\t\(index)\treceipts=\(rows.count)\twarnings=\(warnings.count)\tns=\(elapsed)")
    }
    print("RECEIPT_BENCH\t\(checksum ?? "")\t" + durations.map(String.init).joined(separator: ","))
}
