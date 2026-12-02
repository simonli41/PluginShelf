import Foundation

public enum PluginKind: String, CaseIterable, Codable, Sendable {
    case effect = "效果器", instrument = "乐器", midi = "MIDI 效果", mixed = "多用途", unknown = "未识别"

    package static let mixedFilterKinds: [PluginKind] = [.effect, .instrument]

    var synonyms: [String] {
        switch self {
        case .effect: return ["fx", "effect", "效果"]
        case .instrument: return ["instrument", "inst", "synth"]
        case .midi: return ["midi"]
        case .mixed: return ["mixed", "hybrid"]
        case .unknown: return ["unknown"]
        }
    }
}

public struct CatalogMetadata: Hashable, Codable, Sendable {
    public var vendor: String?
    public var vendorSource: VendorSource?
    public var kind: PluginKind = .unknown
    public var tags: [String] = []
    public var family: String?
    public var variant: String?
    public var fileCreated: Date?
    public var detectedVendor: String { vendor ?? "未识别" }
    public var detectedKind: PluginKind { kind }

    init(name: String, format: Format, info: [String: Any], module: [String: Any], fileCreated: Date?,
         parentFolders: ArraySlice<String> = []) {
        self.fileCreated = fileCreated
        let au = format == .au ? (info["AudioComponents"] as? [[String: Any]] ?? []) : []
        let classes = (module["Classes"] as? [[String: Any]] ?? []).filter {
            ($0["Category"] as? String)?.lowercased() == "audio module class"
        }
        let factory = module["Factory Info"] as? [String: Any]
        let auVendors = au.compactMap { component -> String? in
            guard let label = component["name"] as? String, let colon = label.firstIndex(of: ":") else { return nil }
            return String(label[..<colon])
        }
        let declared = [factory?["Vendor"] as? String] + classes.map { $0["Vendor"] as? String } + auVendors
            + [info["CFBundleVendor"] as? String, info["Manufacturer"] as? String]
        if let name = declared.lazy.compactMap(VendorCatalog.declaredName).first {
            vendor = name
            vendorSource = .metadata
        } else if let identifier = info["CFBundleIdentifier"] as? String,
                  let name = VendorCatalog.name(forBundleIdentifier: identifier) {
            vendor = name
            vendorSource = .bundleIdentifier
        } else if let inferred = VendorCatalog.nearestParent(in: parentFolders) {
            vendor = inferred.name
            vendorSource = inferred.source
        }
        let kindCodes = Set(au.compactMap { ($0["type"] as? String)?.lowercased() })
        let groups = classes.compactMap { $0["Sub Categories"] as? [String] }
        let vst: [String] = groups.joined().flatMap { category in
            category.split(separator: "|").map(String.init)
        }
        let categories = Set(vst.map { $0.lowercased() })
        var kinds = Set<PluginKind>()
        if !kindCodes.isDisjoint(with: ["aumu"]) || categories.contains("instrument") { kinds.insert(.instrument) }
        if !kindCodes.isDisjoint(with: ["aufx", "aumf", "aupn"]) || categories.contains("fx") { kinds.insert(.effect) }
        if kindCodes.contains("aumi") { kinds.insert(.midi) }
        kind = kinds.count > 1 ? .mixed : (kinds.first ?? .unknown)
        tags = Array(Set(vst.filter { !["fx", "instrument"].contains($0.lowercased()) })).sorted()
        if vendor == "Acustica Audio" {
            (family, variant) = acquaFamily(name)
        } else {
            family = name
        }
    }
}

func clean(_ value: String?) -> String? {
    guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
    return value
}

private func acquaFamily(_ name: String) -> (String, String?) {
    let expression = #"(?i)^([A-Z][A-Z -]*?)(?:[ _-]*([0-9]+(?:\.[0-9]+)*))?((?:[ _-]*(?:ZERO[ _-]*LATENCY|ZL|COMP(?:RESSOR)?|PRE(?:AMP)?|EQ|STRIP))*)$"#
    guard let regex = try? NSRegularExpression(pattern: expression),
          let match = regex.firstMatch(in: name, range: NSRange(name.startIndex..., in: name)),
          let stemRange = Range(match.range(at: 1), in: name) else { return (name, nil) }
    let stem = name[stemRange].trimmingCharacters(in: CharacterSet(charactersIn: " _-"))
    guard stem.count >= 3 else { return (name, nil) }
    let number = Range(match.range(at: 2), in: name).map { String(name[$0]) }
    let suffix = Range(match.range(at: 3), in: name).map { String(name[$0]) } ?? ""
    // With no explicit separator or release number, keep ambiguous alphabetic names intact.
    guard number != nil || suffix.first.map({ " _-".contains($0) }) == true else { return (name, nil) }
    let mode = suffix.trimmingCharacters(in: CharacterSet(charactersIn: " _-")).uppercased()
    return (stem.uppercased(), [number.map { "版本 " + $0 }, mode.isEmpty ? nil : mode].compactMap { $0 }.joined(separator: " · "))
}

func folded(_ value: String) -> String {
    value.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
}

public struct CatalogOverride: Hashable, Codable, Sendable {
    public var vendor: String?
    public var kind: PluginKind?
    public var family: String?
    public init(vendor: String? = nil, kind: PluginKind? = nil, family: String? = nil) {
        self.vendor = clean(vendor); self.kind = kind; self.family = clean(family)
    }
    public var isEmpty: Bool { vendor == nil && kind == nil && family == nil }
}

public struct CatalogItem: Identifiable, Sendable {
    public let plugin: Plugin
    public let vendor: String
    public let vendorSource: VendorSource?
    public let kind: PluginKind
    public let family: String
    public let variant: String?
    public let receiptDate: Date?
    public let favorite: Bool
    public var id: String { plugin.id }
    public var date: Date? { receiptDate ?? plugin.metadata?.fileCreated }
    public var dateSource: String { receiptDate != nil ? "安装收据" : date != nil ? "文件创建时间" : "无日期记录" }
    public var familyKey: String { folded(vendor) + "\u{1f}" + folded(family) }

    public init(_ plugin: Plugin, receiptDate: Date? = nil, override: CatalogOverride? = nil, favorite: Bool = false,
                relatedKind: PluginKind? = nil) {
        self.plugin = plugin; self.receiptDate = receiptDate; self.favorite = favorite
        vendor = override?.vendor ?? plugin.metadata?.vendor ?? "未识别"
        vendorSource = override?.vendor == nil ? plugin.metadata?.vendorSource : .manual
        let detectedKind = plugin.metadata?.kind ?? .unknown
        kind = override?.kind ?? (detectedKind == .unknown ? relatedKind ?? .unknown : detectedKind)
        family = override?.family ?? plugin.metadata?.family ?? plugin.name
        variant = plugin.metadata?.variant
    }

    public func matches(_ query: String) -> Bool {
        CatalogQuery(query).matches(self)
    }
}

public struct CatalogQuery {
    private struct Term {
        let field: String
        let value: String
        let negative: Bool
        let dayInterval: DateInterval?
        let canonicalVendor: String?

        init(field: String, value: String, negative: Bool) {
            self.field = field
            self.value = value
            self.negative = negative
            switch field {
            case "vendor", "厂家", "厂商":
                dayInterval = nil
                canonicalVendor = VendorCatalog.recognizedName(value)
            case "after", "before", "date", "晚于", "早于", "日期":
                dayInterval = day(value).flatMap { Calendar.current.dateInterval(of: .day, for: $0) }
                canonicalVendor = nil
            default:
                dayInterval = nil
                canonicalVendor = nil
            }
        }
    }
    private let terms: [Term]

    public init(_ text: String) {
        var tokens: [String] = []
        var token = ""
        var closingQuote: Character?
        for character in text {
            if let expected = closingQuote {
                if character == expected { closingQuote = nil }
                else { token.append(character) }
                continue
            }
            switch character {
            case "\"": closingQuote = "\""
            case "“": closingQuote = "”"
            case "「": closingQuote = "」"
            case "：": token.append(":")
            case _ where character.isWhitespace:
                if !token.isEmpty {
                    tokens.append(token)
                    token = ""
                }
            default:
                token.append(character)
            }
        }
        if !token.isEmpty { tokens.append(token) }
        terms = tokens.compactMap { token in
            let negative = token.hasPrefix("-") && token.count > 1
            let word = negative ? String(token.dropFirst()) : token
            let parts = word.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
            if parts.count == 2 && !parts[1].isEmpty {
                return Term(field: folded(String(parts[0])), value: folded(String(parts[1])), negative: negative)
            }
            return Term(field: "", value: folded(word), negative: negative)
        }
    }

    public func matches(_ item: CatalogItem) -> Bool {
        guard !terms.isEmpty else { return true }
        let p = item.plugin
        var allFields: [String] = []
        return terms.allSatisfy { term in
            var fields: [String]
            switch term.field {
            case "vendor", "厂家", "厂商":
                if let brand = term.canonicalVendor {
                    return (VendorCatalog.canonicalName(item.vendor) == brand) != term.negative
                }
                fields = [item.vendor]
            case "type", "类型":
                fields = [item.kind.rawValue] + item.kind.synonyms
                if item.kind == .mixed {
                    fields += PluginKind.mixedFilterKinds.flatMap { [$0.rawValue] + $0.synonyms }
                }
            case "format", "格式": fields = [p.format.rawValue]
            case "version", "版本": fields = [p.version, item.variant ?? ""]
            case "family", "产品": fields = [item.family]
            case "path", "路径": fields = [p.path]
            case "id": fields = [p.bundleID]
            case "after", "before", "date", "晚于", "早于", "日期":
                guard let date = item.date, let interval = term.dayInterval else { return term.negative }
                let matched: Bool
                switch term.field {
                case "after", "晚于": matched = date >= interval.end
                case "before", "早于": matched = date < interval.start
                default: matched = date >= interval.start && date < interval.end
                }
                return matched != term.negative
            default:
                if allFields.isEmpty {
                    allFields = [p.name, p.bundleID, p.path, p.version, p.format.rawValue, item.vendor, item.family,
                                 item.variant ?? "", item.kind.rawValue] + item.kind.synonyms + (p.metadata?.tags ?? [])
                }
                let value = term.field.isEmpty ? term.value : term.field + ":" + term.value
                return allFields.contains { folded($0).contains(value) } != term.negative
            }
            return fields.contains { folded($0).contains(term.value) } != term.negative
        }
    }
}


private func day(_ input: String) -> Date? {
    let separator: Character = input.contains("/") ? "/" : "-"
    let parts = input.split(separator: separator, omittingEmptySubsequences: false)
    guard parts.count == 3, parts[0].count == 4,
          (1...2).contains(parts[1].count), (1...2).contains(parts[2].count),
          let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]) else { return nil }
    let calendar = Calendar(identifier: .gregorian)
    let components = DateComponents(year: year, month: month, day: day)
    guard let date = calendar.date(from: components),
          calendar.component(.year, from: date) == year,
          calendar.component(.month, from: date) == month,
          calendar.component(.day, from: date) == day else { return nil }
    return date
}
