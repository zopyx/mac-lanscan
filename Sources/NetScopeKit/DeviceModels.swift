import Foundation

// MARK: - Apple hardware identifiers ("NDI")

/// Mapping of Apple model identifiers (`hw.model` / Bonjour `model` / AirPlay `am`) to a
/// human readable product name, plus normalisers for printer `ty` strings, Google Cast
/// `md` strings and HomeKit category identifiers.
///
/// A note on fidelity: the identifiers below follow the mapping requested by the NetScope
/// build contract. Apple reuses identifier families across marketing generations, so a few
/// entries (notably `AppleTV6,2`, `iPhone15,2`) intentionally follow the contract table even
/// where Apple's own numbering differs. Unrecognised identifiers are never an error: they are
/// rendered as a cleaned-up family name plus the raw identifier.
public enum AppleModels {

    /// Model identifier → product name. Case sensitive on purpose (ids are case sensitive).
    static let table: [String: String] = [
        // Apple TV ---------------------------------------------------------------
        "AppleTV1,1": "Apple TV (1st generation)",
        "AppleTV2,1": "Apple TV (2nd generation)",
        "AppleTV3,1": "Apple TV (3rd generation)",
        "AppleTV3,2": "Apple TV (3rd generation, rev. A)",
        "AppleTV5,3": "Apple TV HD",
        "AppleTV6,2": "Apple TV 4K (2nd gen)",
        "AppleTV11,1": "Apple TV 4K (3rd gen)",
        "AppleTV14,1": "Apple TV 4K (4th gen)",
        "AudioAccessory1,1": "HomePod (1st gen)",
        "AudioAccessory1,2": "HomePod (1st gen)",
        "AudioAccessory5,1": "HomePod mini",
        "AudioAccessory6,1": "HomePod (2nd gen)",
        "AudioAccessory6,2": "HomePod (2nd gen)",

        // MacBook Pro ------------------------------------------------------------
        "MacBookPro11,1": "MacBook Pro 13-inch (2013)",
        "MacBookPro11,2": "MacBook Pro 15-inch (2013)",
        "MacBookPro11,3": "MacBook Pro 15-inch (2014)",
        "MacBookPro11,4": "MacBook Pro 15-inch (2015)",
        "MacBookPro11,5": "MacBook Pro 15-inch (2015)",
        "MacBookPro12,1": "MacBook Pro 13-inch (2015)",
        "MacBookPro13,1": "MacBook Pro 13-inch (2016, two ports)",
        "MacBookPro13,2": "MacBook Pro 13-inch (2016, four ports)",
        "MacBookPro13,3": "MacBook Pro 15-inch (2016)",
        "MacBookPro14,1": "MacBook Pro 13-inch (2017, two ports)",
        "MacBookPro14,2": "MacBook Pro 13-inch (2017, four ports)",
        "MacBookPro14,3": "MacBook Pro 15-inch (2017)",
        "MacBookPro15,1": "MacBook Pro 15-inch (2018)",
        "MacBookPro15,2": "MacBook Pro 13-inch (2018)",
        "MacBookPro15,3": "MacBook Pro 15-inch (2019)",
        "MacBookPro15,4": "MacBook Pro 13-inch (2019, two ports)",
        "MacBookPro16,1": "MacBook Pro 16-inch (2019)",
        "MacBookPro16,2": "MacBook Pro 13-inch (2020, four ports)",
        "MacBookPro16,3": "MacBook Pro 13-inch (2020, two ports)",
        "MacBookPro16,4": "MacBook Pro 16-inch (2019)",
        "MacBookPro17,1": "MacBook Pro 13-inch (M1, 2020)",
        "MacBookPro18,1": "MacBook Pro 16-inch (M1 Pro, 2021)",
        "MacBookPro18,2": "MacBook Pro 16-inch (M1 Max, 2021)",
        "MacBookPro18,3": "MacBook Pro 14-inch",
        "MacBookPro18,4": "MacBook Pro 14-inch (M1 Max, 2021)",
        "Mac14,5": "MacBook Pro 14-inch (M2 Pro, 2023)",
        "Mac14,6": "MacBook Pro 16-inch (M2 Max, 2023)",
        "Mac14,9": "MacBook Pro 14-inch (M3, 2023)",
        "Mac14,10": "MacBook Pro 16-inch (M3 Pro, 2023)",
        "Mac15,3": "MacBook Pro 14-inch (M3, 2023)",
        "Mac15,6": "MacBook Pro 14-inch (M3 Pro, 2023)",
        "Mac15,7": "MacBook Pro 16-inch (M3 Pro, 2023)",
        "Mac15,8": "MacBook Pro 14-inch (M3 Max, 2023)",
        "Mac15,9": "MacBook Pro 16-inch (M3 Max, 2023)",
        "Mac15,10": "MacBook Pro 14-inch (M3 Max, 2023)",
        "Mac15,11": "MacBook Pro 16-inch (M3 Max, 2023)",
        "Mac16,1": "MacBook Pro 14-inch (M4, 2024)",
        "Mac16,5": "MacBook Pro 16-inch (M4 Max, 2024)",
        "Mac16,6": "MacBook Pro 14-inch (M4 Pro, 2024)",
        "Mac16,7": "MacBook Pro 16-inch (M4 Pro, 2024)",
        "Mac16,8": "MacBook Pro 14-inch (M4 Max, 2024)",

        // MacBook Air / MacBook --------------------------------------------------
        "MacBook9,1": "MacBook (12-inch, 2016)",
        "MacBook10,1": "MacBook (12-inch, 2017)",
        "MacBookAir7,2": "MacBook Air 13-inch (2015)",
        "MacBookAir8,1": "MacBook Air 13-inch (Retina, 2018)",
        "MacBookAir8,2": "MacBook Air 13-inch (Retina, 2019)",
        "MacBookAir9,1": "MacBook Air 13-inch (2020)",
        "MacBookAir10,1": "MacBook Air 13-inch (M1, 2020)",
        "Mac14,2": "MacBook Air 13-inch (M2, 2022)",
        "Mac14,15": "MacBook Air 15-inch (M2, 2023)",
        "Mac15,12": "MacBook Air 13-inch (M3, 2024)",
        "Mac15,13": "MacBook Air 15-inch (M3, 2024)",
        "Mac16,12": "MacBook Air 13-inch (M4, 2025)",
        "Mac16,13": "MacBook Air 15-inch (M4, 2025)",

        // Mac mini / Studio / Pro ------------------------------------------------
        "Macmini6,1": "Mac mini (2012)",
        "Macmini7,1": "Mac mini (2014)",
        "Macmini8,1": "Mac mini (2018)",
        "Macmini9,1": "Mac mini (M1, 2020)",
        "Mac14,3": "Mac mini (M2, 2023)",
        "Mac14,12": "Mac mini (M2 Pro, 2023)",
        "Mac16,10": "Mac mini (M4, 2024)",
        "Mac16,11": "Mac mini (M4 Pro, 2024)",
        "Mac13,1": "Mac Studio (M1 Max, 2022)",
        "Mac13,2": "Mac Studio (M1 Ultra, 2022)",
        "Mac14,13": "Mac Studio (M2 Max, 2023)",
        "Mac14,14": "Mac Studio (M2 Ultra, 2023)",
        "Mac15,14": "Mac Studio (M3 Ultra, 2025)",
        "Mac16,9": "Mac Studio (M4 Max, 2025)",
        "MacPro5,1": "Mac Pro (2010)",
        "MacPro6,1": "Mac Pro (2013)",
        "MacPro7,1": "Mac Pro (2019)",
        "Mac14,8": "Mac Pro (M2 Ultra, 2023)",

        // iMac -------------------------------------------------------------------
        "iMac13,1": "iMac 21.5-inch (2012)",
        "iMac14,2": "iMac 27-inch (2013)",
        "iMac18,1": "iMac 21.5-inch (2017)",
        "iMac18,3": "iMac 27-inch (2017)",
        "iMac19,1": "iMac 27-inch (2019)",
        "iMac19,2": "iMac 21.5-inch (2019)",
        "iMac20,1": "iMac 27-inch (2020)",
        "iMac20,2": "iMac 27-inch (2020)",
        "iMac21,1": "iMac 24-inch (M1, 2021)",
        "iMac21,2": "iMac 24-inch (M1, 2021, 8-core GPU)",
        "iMacPro1,1": "iMac Pro (2017)",
        "Mac15,4": "iMac 24-inch (M3, 2023)",
        "Mac15,5": "iMac 24-inch (M3, 2023)",
        "Mac16,2": "iMac 24-inch (M4, 2024)",
        "Mac16,3": "iMac 24-inch (M4, 2024)",
        "Mac16,4": "iMac 24-inch (M4, 2024)",

        // iPhone -----------------------------------------------------------------
        "iPhone11,2": "iPhone XS",
        "iPhone11,8": "iPhone XR",
        "iPhone12,1": "iPhone 11",
        "iPhone12,3": "iPhone 11 Pro",
        "iPhone12,5": "iPhone 11 Pro Max",
        "iPhone12,8": "iPhone SE (2nd gen)",
        "iPhone13,1": "iPhone 12 mini",
        "iPhone13,2": "iPhone 12",
        "iPhone13,3": "iPhone 12 Pro",
        "iPhone13,4": "iPhone 12 Pro Max",
        "iPhone14,4": "iPhone 13 mini",
        "iPhone14,5": "iPhone 13",
        "iPhone14,2": "iPhone 13 Pro",
        "iPhone14,3": "iPhone 13 Pro Max",
        "iPhone14,6": "iPhone SE (3rd gen)",
        "iPhone14,7": "iPhone 14",
        "iPhone14,8": "iPhone 14 Plus",
        "iPhone15,2": "iPhone 15 Pro",
        "iPhone15,3": "iPhone 15 Pro Max",
        "iPhone15,4": "iPhone 15",
        "iPhone15,5": "iPhone 15 Plus",
        "iPhone16,1": "iPhone 15 Pro",
        "iPhone16,2": "iPhone 15 Pro Max",
        "iPhone17,1": "iPhone 16 Pro",
        "iPhone17,2": "iPhone 16 Pro Max",
        "iPhone17,3": "iPhone 16",
        "iPhone17,4": "iPhone 16 Plus",
        "iPhone17,5": "iPhone 16e",

        // iPad -------------------------------------------------------------------
        "iPad7,11": "iPad 10.2-inch (7th gen)",
        "iPad7,12": "iPad 10.2-inch (7th gen)",
        "iPad8,1": "iPad Pro 11-inch (1st gen)",
        "iPad8,9": "iPad Pro 11-inch (2nd gen)",
        "iPad8,11": "iPad Pro 12.9-inch (4th gen)",
        "iPad11,1": "iPad mini (5th gen)",
        "iPad11,6": "iPad 10.2-inch (8th gen)",
        "iPad12,1": "iPad 10.2-inch (9th gen)",
        "iPad12,2": "iPad 10.2-inch (9th gen)",
        "iPad13,1": "iPad Air (4th gen)",
        "iPad13,2": "iPad Air (4th gen)",
        "iPad13,4": "iPad Pro 11-inch (3rd gen)",
        "iPad13,8": "iPad Pro 12.9-inch (5th gen)",
        "iPad13,9": "iPad Pro 12.9-inch (5th gen)",
        "iPad13,16": "iPad Air (5th gen)",
        "iPad13,18": "iPad (10th gen)",
        "iPad13,19": "iPad (10th gen)",
        "iPad14,1": "iPad mini (6th gen)",
        "iPad14,2": "iPad mini (6th gen)",
        "iPad14,3": "iPad Pro 11-inch (4th gen)",
        "iPad14,5": "iPad Pro 12.9-inch (6th gen)",
        "iPad14,8": "iPad Air 11-inch (M2, 2024)",
        "iPad14,9": "iPad Air 13-inch (M2, 2024)",
        "iPad16,1": "iPad mini (A17 Pro, 2024)",
        "iPad16,3": "iPad Pro 11-inch (M4, 2024)",
        "iPad16,5": "iPad Pro 13-inch (M4, 2024)",
        "iPad16,6": "iPad Pro 13-inch (M4, 2024)",

        // Apple Watch ------------------------------------------------------------
        "Watch5,1": "Apple Watch Series 5 (40mm)",
        "Watch5,2": "Apple Watch Series 5 (44mm)",
        "Watch5,3": "Apple Watch SE (40mm)",
        "Watch5,4": "Apple Watch SE (44mm)",
        "Watch6,1": "Apple Watch Series 6 (40mm)",
        "Watch6,2": "Apple Watch Series 6 (44mm)",
        "Watch6,3": "Apple Watch SE (40mm)",
        "Watch6,4": "Apple Watch SE (44mm)",
        "Watch6,6": "Apple Watch Series 7 (41mm)",
        "Watch6,7": "Apple Watch Series 7 (45mm)",
        "Watch6,8": "Apple Watch Series 7 (41mm, cellular)",
        "Watch6,9": "Apple Watch Series 7 (45mm, cellular)",
        "Watch6,10": "Apple Watch Series 8 (41mm)",
        "Watch6,11": "Apple Watch Series 8 (45mm)",
        "Watch6,12": "Apple Watch Series 8 (45mm, cellular)",
        "Watch6,13": "Apple Watch SE (2nd gen, 40mm)",
        "Watch6,14": "Apple Watch Ultra (49mm)",
        "Watch6,15": "Apple Watch Ultra (49mm, cellular)",
        "Watch6,16": "Apple Watch Series 8 (41mm, cellular)",
        "Watch7,1": "Apple Watch Series 9 (41mm)",
        "Watch7,2": "Apple Watch Series 9 (45mm)",
        "Watch7,3": "Apple Watch Series 9 (41mm, cellular)",
        "Watch7,4": "Apple Watch Series 9 (45mm, cellular)",
        "Watch7,5": "Apple Watch Ultra 2 (49mm)",

        // Audio / wearables / vision --------------------------------------------
        "AirPods1,1": "AirPods (1st gen)",
        "AirPods2,1": "AirPods (2nd gen)",
        "AirPods1,3": "AirPods (3rd gen)",
        "AirPodsPro1,1": "AirPods Pro",
        "AirPodsPro2,1": "AirPods Pro (2nd gen)",
        "AirPods3,1": "AirPods Max",
        "AudioAccessory4,1": "AirPods Max",
        "RealityDevice14,1": "Apple Vision Pro",
        "RealityDevice14,2": "Apple Vision Pro",
        "VirtualMac2,1": "Virtual Mac",
        "VirtualMac3,1": "Virtual Mac",
    ]

    /// Family prefixes used to turn an unknown identifier into something readable.
    private static let families: [(prefix: String, name: String)] = [
        ("AppleTV", "Apple TV"),
        ("AudioAccessory", "HomePod"),
        ("iMacPro", "iMac Pro"),
        ("iMac", "iMac"),
        ("MacBookPro", "MacBook Pro"),
        ("MacBookAir", "MacBook Air"),
        ("MacBook", "MacBook"),
        ("Macmini", "Mac mini"),
        ("MacPro", "Mac Pro"),
        ("Mac", "Mac"),
        ("iPhone", "iPhone"),
        ("iPad", "iPad"),
        ("Watch", "Apple Watch"),
        ("AirPods", "AirPods"),
        ("RealityDevice", "Apple Vision Pro"),
        ("VirtualMac", "Virtual Mac"),
        ("TimeCapsule", "AirPort Time Capsule"),
        ("AirPort", "AirPort"),
    ]

    /// Exact product name for a known identifier, nil otherwise.
    public static func name(for identifier: String) -> String? {
        let key = identifier.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return nil }
        return table[key]
    }

    /// Best-effort product name. Never nil and never crashes: unknown identifiers are rendered
    /// as "<family> (<identifier>)".
    public static func displayName(for identifier: String) -> String {
        let key = identifier.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return "Unknown Apple device" }
        if let known = table[key] { return known }
        if let family = familyName(for: key) { return "\(family) (\(key))" }
        return "Apple device (\(key))"
    }

    /// "Apple" when the string looks like an Apple model identifier and we can say something
    /// about it, otherwise nil.
    public static func vendorHint(for identifier: String) -> String? {
        let key = identifier.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return nil }
        if table[key] != nil || familyName(for: key) != nil { return "Apple" }
        // Apple ids always look like "Family<major>,<minor>".
        let parts = key.split(separator: ",")
        if parts.count == 2, !parts[0].isEmpty, parts[1].allSatisfy(\.isNumber),
           parts[0].first?.isUppercase == true {
            return "Apple"
        }
        return nil
    }

    public static func isKnown(_ identifier: String) -> Bool { name(for: identifier) != nil }

    /// Every identifier in the table, sorted (used by tests and diagnostics).
    public static var knownIdentifiers: [String] { table.keys.sorted() }

    private static func familyName(for identifier: String) -> String? {
        families.first { identifier.hasPrefix($0.prefix) }?.name
    }
}

// MARK: - Printers

public enum PrinterModels {

    /// Brand spellings as they appear in IPP `ty` / `usb_MDL`, normalised to one label.
    private static let brands: [(match: [String], label: String)] = [
        (["hewlett-packard", "hewlett packard", "hp inc", "hp"], "HP"),
        (["brother"], "Brother"),
        (["canon"], "Canon"),
        (["epson", "seiko epson"], "Epson"),
        (["xerox"], "Xerox"),
        (["lexmark"], "Lexmark"),
        (["samsung"], "Samsung"),
        (["ricoh"], "Ricoh"),
        (["kyocera", "kyocera document solutions"], "Kyocera"),
        (["konica minolta", "konicaminolta"], "Konica Minolta"),
        (["fuji xerox", "fujifilm", "fuji film"], "Fuji Xerox"),
        (["sharp"], "Sharp"),
        (["toshiba"], "Toshiba"),
        (["oki data", "oki"], "OKI"),
        (["dell"], "Dell"),
        (["pantum"], "Pantum"),
        (["zebra"], "Zebra"),
        (["dymo"], "DYMO"),
        (["citizen"], "Citizen"),
        (["star micronics", "star"], "Star"),
    ]

    /// "Brother HL-L2350DW series" → "Brother HL-L2350DW".
    /// "HP LaserJet M404" → "HP LaserJet M404". "Canon TR8600 series" → "Canon TR8600".
    /// Returns nil for empty input.
    public static func brandAndModel(fromTY raw: String?) -> String? {
        guard let raw else { return nil }
        var text = raw.replacingOccurrences(of: "\u{0}", with: " ")
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }

        // Parenthesised noise such as "(Copy 1)" or "HP LaserJet M404 (USB)".
        text = text.replacingOccurrences(of: "\\(copy [^)]*\\)", with: "",
                                        options: [.regularExpression, .caseInsensitive])
        // Common suffixes that carry no information.
        text = text.replacingOccurrences(of: "\\s+series$", with: "",
                                         options: [.regularExpression, .caseInsensitive])
        text = text.replacingOccurrences(of: "\\s+printer$", with: "",
                                         options: [.regularExpression, .caseInsensitive])
        text = collapseWhitespace(text)
        text = text.trimmingCharacters(in: CharacterSet(charactersIn: " -–—,;:"))
        guard !text.isEmpty else { return nil }

        // Normalise the brand at the front (or anywhere, for strings like "LaserJet M404 HP").
        let lowered = text.lowercased()
        for brand in brands {
            for alias in brand.match {
                if lowered.hasPrefix(alias) {
                    let rest = text.dropFirst(alias.count)
                    let remainder = rest.trimmingCharacters(in: CharacterSet(charactersIn: " -–—,;:"))
                    if remainder.isEmpty { return brand.label }
                    return "\(brand.label) \(remainder)"
                }
            }
        }
        for brand in brands {
            for alias in brand.match where lowered.contains(alias) {
                // Keep the original order, only canonicalise the brand token.
                let cleaned = text.replacingOccurrences(of: alias, with: brand.label,
                                                        options: [.caseInsensitive])
                return collapseWhitespace(cleaned)
            }
        }
        // Unknown brand: return the cleaned string, it is still better than nothing.
        return text
    }

    /// Brand alone, if it can be determined.
    public static func brand(fromTY raw: String?) -> String? {
        guard let name = brandAndModel(fromTY: raw) else { return nil }
        return brands.first { name.hasPrefix($0.label) }?.label
    }

    private static func collapseWhitespace(_ text: String) -> String {
        text.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\n" })
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
    }
}

// MARK: - Google Cast

public enum CastModels {

    /// `md` (model description) from `_googlecast._tcp` TXT → product name.
    private static let table: [String: String] = [
        "chromecast": "Chromecast",
        "chromecast ultra": "Chromecast Ultra",
        "chromecast audio": "Chromecast Audio",
        "chromecast with google tv": "Chromecast with Google TV",
        "chromecast with google tv (4k)": "Chromecast with Google TV (4K)",
        "chromecast with google tv (hd)": "Chromecast with Google TV (HD)",
        "google cast group": "Google Cast group",
        "google home": "Google Home",
        "google home mini": "Google Home Mini",
        "google home max": "Google Home Max",
        "google nest mini": "Google Nest Mini",
        "google nest audio": "Google Nest Audio",
        "google nest hub": "Google Nest Hub",
        "google nest hub max": "Google Nest Hub Max",
        "google nest hub (2nd gen)": "Google Nest Hub (2nd gen)",
        "google nest wifi router": "Google Nest Wifi Router",
        "google nest wifi point": "Google Nest Wifi Point",
        "google wifi": "Google Wifi",
        "google streamer": "Google TV Streamer",
        "google tv streamer": "Google TV Streamer",
        "google nest doorbell": "Google Nest Doorbell",
        "google nest cam": "Google Nest Cam",
        "google nest thermostat": "Google Nest Thermostat",
        "shield android tv": "NVIDIA Shield TV",
        "nvidia shield tv": "NVIDIA Shield TV",
        "mibox": "Xiaomi Mi Box",
    ]

    /// Known product name for an `md` value, or a cleaned-up fallback for unknown ones.
    /// The fallback keeps the vendor string intact (e.g. "Google Nest Wifi Router").
    public static func name(forMD raw: String?) -> String? {
        guard let raw else { return nil }
        let key = raw.replacingOccurrences(of: "\u{0}", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return nil }
        if let known = table[key.lowercased()] { return known }
        // "Chromecast Ultra (2nd gen)" style variants.
        let lowered = key.lowercased()
        if lowered.hasPrefix("chromecast") {
            return key.replacingOccurrences(of: "chromecast", with: "Chromecast",
                                            options: [.caseInsensitive])
        }
        if lowered.hasPrefix("google ") || lowered.hasPrefix("nvidia ") {
            return key
        }
        return key
    }

    public static func vendorHint(forMD raw: String?) -> String? {
        guard let key = raw?.lowercased() else { return nil }
        if key.contains("chromecast") || key.contains("google") { return "Google" }
        if key.contains("nvidia") || key.contains("shield") { return "NVIDIA" }
        if key.contains("xiaomi") || key.contains("mibox") { return "Xiaomi" }
        return nil
    }
}

// MARK: - HomeKit

public enum HomeKitCategories {

    private static let table: [Int: String] = [
        1: "Other",
        2: "Bridge",
        3: "Fan",
        4: "Garage Door Opener",
        5: "Lightbulb",
        6: "Door Lock",
        7: "Outlet",
        8: "Switch",
        9: "Thermostat",
        10: "Sensor",
        11: "Security System",
        12: "Door",
        13: "Window",
        14: "Window Covering",
        15: "Programmable Switch",
        16: "Range Extender",
        17: "IP Camera",
        18: "Video Doorbell",
        19: "Air Purifier",
        20: "Air Conditioner",
        21: "Air Humidifier",
        22: "Air Dehumidifier",
        23: "Sprinkler",
        24: "Faucet",
        25: "Shower System",
        26: "Television",
        27: "Target Controller",
        28: "Router",
        29: "Audio Receiver",
        30: "Battery",
        31: "Speaker",
        32: "Apple TV",
        33: "Doorbell",
    ]

    /// `ci` from `_hap._tcp` TXT. Accepts a single value or a comma separated list
    /// (HomeKit bridges publish e.g. "5,6") and returns the first known category.
    public static func name(for ci: String?) -> String? {
        guard let ci else { return nil }
        for part in ci.split(separator: ",") {
            let trimmed = part.trimmingCharacters(in: .whitespaces)
            if let value = Int(trimmed), let name = table[value] { return name }
        }
        return nil
    }

    public static func name(forCategory value: Int) -> String? { table[value] }
}

// MARK: - Text record → identification

/// One identification candidate derived from a Bonjour TXT record.
public struct DeviceIdentity: Sendable, Hashable {
    /// Human readable product, e.g. "Apple TV 4K (2nd gen)".
    public var text: String
    /// Vendor when it can be derived without the OUI table.
    public var vendor: String?
    /// Higher wins when several services describe the same address.
    public var priority: Int

    public init(text: String, vendor: String?, priority: Int) {
        self.text = text
        self.vendor = vendor
        self.priority = priority
    }
}

/// Maps Bonjour service types plus decoded TXT records to an identification.
///
/// Priority (highest first): `_device-info` / `_airplay` model, `_googlecast` md,
/// `_hap` md, printer `ty`.
public enum ServiceIdentity {

    public static func identify(serviceType: String, txt rawTXT: [String: String]) -> DeviceIdentity? {
        let type = normaliseType(serviceType)
        // DNS-SD keys are case insensitive; normalise once so "usb_MDL" == "usb_mdl".
        var txt: [String: String] = [:]
        for (key, value) in rawTXT { txt[key.lowercased()] = value }
        let model = firstNonEmpty(txt["model"], txt["md"], txt["am"])

        switch type {
        case "_device-info._tcp":
            guard let model else { return nil }
            return appleIdentity(model, priority: 100)

        case "_airplay._tcp":
            // Apple TVs announce the model in "am"; third-party TVs use "model"/"manufacturer".
            if let am = firstNonEmpty(txt["am"]) {
                return appleIdentity(am, priority: 90)
            }
            if let manufacturer = firstNonEmpty(txt["manufacturer"]),
               let model = firstNonEmpty(txt["model"]) {
                return DeviceIdentity(text: "\(manufacturer) \(model)",
                                      vendor: manufacturer, priority: 90)
            }
            return nil

        case "_raop._tcp":
            if let am = firstNonEmpty(txt["am"]) {
                return appleIdentity(am, priority: 80)
            }
            if let model = firstNonEmpty(txt["model"]) {
                return appleIdentity(model, priority: 80)
            }
            return nil

        case "_googlecast._tcp":
            let md = firstNonEmpty(txt["md"])
            if let md, let name = CastModels.name(forMD: md) {
                return DeviceIdentity(text: name, vendor: CastModels.vendorHint(forMD: md) ?? "Google",
                                      priority: 70)
            }
            if let fn = firstNonEmpty(txt["fn"]) {
                return DeviceIdentity(text: fn, vendor: "Google", priority: 70)
            }
            return nil

        case "_hap._tcp":
            if let model = firstNonEmpty(txt["model"]) {
                return appleIdentity(model, priority: 60)
            }
            if let md = firstNonEmpty(txt["md"]) {
                let category = HomeKitCategories.name(for: txt["ci"])
                let text = [md, category.map { "HomeKit \($0)" } ?? ""]
                    .filter { !$0.isEmpty }
                    .joined(separator: " · ")
                return DeviceIdentity(text: text, vendor: "HomeKit", priority: 60)
            }
            if let category = HomeKitCategories.name(for: txt["ci"]) {
                return DeviceIdentity(text: "HomeKit \(category)", vendor: "HomeKit", priority: 60)
            }
            return nil

        case "_ipp._tcp", "_ipps._tcp", "_printer._tcp", "_pdl-datastream._tcp":
            let ty = firstNonEmpty(txt["ty"], txt["usb_mdl"], txt["product"], txt["md"])
            guard let ty, let name = PrinterModels.brandAndModel(fromTY: ty) else { return nil }
            return DeviceIdentity(text: name, vendor: PrinterModels.brand(fromTY: ty), priority: 50)

        case "_companion-link._tcp":
            if let model = firstNonEmpty(txt["model"]) {
                return appleIdentity(model, priority: 40)
            }
            return nil

        default:
            return nil
        }
    }

    /// Device-info style Apple model id, with a vendor hint but a cleaned fallback.
    private static func appleIdentity(_ model: String, priority: Int) -> DeviceIdentity {
        let vendor = AppleModels.vendorHint(for: model)
        let text = vendor == nil ? model : AppleModels.displayName(for: model)
        return DeviceIdentity(text: text, vendor: vendor, priority: priority)
    }

    private static func firstNonEmpty(_ values: String?...) -> String? {
        for value in values {
            if let value {
                let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { return trimmed }
            }
        }
        return nil
    }

    /// Normalises "_airplay._tcp." / "_airplay._tcp.local" → "_airplay._tcp".
    static func normaliseType(_ type: String) -> String {
        var t = type.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if t.hasSuffix(".") { t.removeLast() }
        if t.hasSuffix(".local") { t.removeLast(6) }
        if t.hasSuffix(".") { t.removeLast() }
        return t
    }
}
