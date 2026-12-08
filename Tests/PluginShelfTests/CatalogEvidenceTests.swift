import Foundation
import Testing
@testable import PluginShelf
@testable import RackCore

@Test func catalogKindInferenceRequiresConsistentEvidenceFromOtherFormats() {
    func plugin(_ path: String, format: Format, kind: PluginKind, vendor: String = "Studio Audio") -> Plugin {
        var metadata = CatalogMetadata(name: "Keys", format: format, info: ["CFBundleVendor": vendor],
                                       module: [:], fileCreated: nil)
        metadata.kind = kind
        return Plugin(path: path, name: "Keys", format: format, scope: "当前用户", version: "1",
                      bundleID: path, modified: .distantPast, link: false, metadata: metadata)
    }

    let unknown = plugin("/unclassified.vst3", format: .vst3, kind: .unknown)
    let sameFormat = plugin("/classified.vst3", format: .vst3, kind: .effect)
    let audioUnit = plugin("/classified.component", format: .au, kind: .instrument)
    let conflicting = plugin("/classified.clap", format: .clap, kind: .effect)
    let differentVendor = plugin("/different.component", format: .au, kind: .midi, vendor: "Other Audio")

    func inferred(_ peers: [Plugin]) -> PluginKind {
        CatalogData([unknown] + peers, receiptDates: [:], overrides: [:], favorites: []).items[0].kind
    }

    #expect(inferred([sameFormat, differentVendor]) == .unknown)
    #expect(inferred([sameFormat, audioUnit, differentVendor]) == .instrument)
    #expect(inferred([sameFormat, audioUnit, conflicting, differentVendor]) == .unknown)
}
