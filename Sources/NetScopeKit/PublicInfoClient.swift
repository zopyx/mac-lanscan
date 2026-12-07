import Foundation

/// Best-effort public network information (WAN IP, ISP, country, city, ASN).
///
/// Two endpoints are queried in parallel and merged; either may fail. The
/// client never throws and returns nil only when both calls fail. A successful
/// result is cached in-process for ten minutes so the footer does not hit the
/// network on every scan.
public struct PublicInfoClient: Sendable {

    private let session: URLSession
    private let timeout: TimeInterval

    public init(sessionConfiguration: URLSessionConfiguration = .ephemeral,
                timeout: TimeInterval = 6) {
        let configuration = (sessionConfiguration.copy() as? URLSessionConfiguration)
            ?? sessionConfiguration
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout
        configuration.waitsForConnectivity = false
        configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        self.session = URLSession(configuration: configuration)
        self.timeout = timeout
    }

    /// Cached result for at most ten minutes, otherwise nil.
    public func fetch() async -> PublicNetworkInfo? {
        if let cached = Self.cache.value(maxAge: 600) { return cached }

        async let detailed = Self.fetchIPAPI(session: session)
        async let addresses = Self.fetchIPify(session: session)
        let (primary, secondary) = await (detailed, addresses)

        guard var merged = primary ?? secondary.map({ PublicNetworkInfo(ipv4: $0) }) else {
            return nil
        }

        if let address = secondary {
            if address.contains(":") {
                if merged.ipv6 == nil { merged.ipv6 = address }
            } else if merged.ipv4 == nil {
                merged.ipv4 = address
            }
        }

        Self.cache.store(merged)
        return merged
    }

    // MARK: - Endpoints

    private static let ipAPIURL = URL(string: "https://ipapi.co/json/")
    private static let ipifyURL = URL(string: "https://api64.ipify.org?format=json")

    /// Full details from ipapi.co.
    private static func fetchIPAPI(session: URLSession) async -> PublicNetworkInfo? {
        guard let url = ipAPIURL else { return nil }
        guard let data = await get(url, session: session) else { return nil }
        guard let response = try? JSONDecoder().decode(IPAPIResponse.self, from: data) else {
            return nil
        }

        var info = PublicNetworkInfo()
        if let address = response.ip, !address.isEmpty {
            if address.contains(":") { info.ipv6 = address } else { info.ipv4 = address }
        }
        info.country = response.countryName
        info.countryCode = response.countryCode
        info.city = response.city
        info.asn = response.asn
        info.organization = response.org
        info.isp = ispName(fromASNOrganisation: response.org)

        // A response with no usable field is a failure.
        if info.ipv4 == nil, info.ipv6 == nil, info.organization == nil,
           info.country == nil, info.asn == nil {
            return nil
        }
        return info
    }

    /// Plain-text-ish address from ipify (`{"ip": "…"}`).
    private static func fetchIPify(session: URLSession) async -> String? {
        guard let url = ipifyURL else { return nil }
        guard let data = await get(url, session: session) else { return nil }
        if let decoded = try? JSONDecoder().decode(IPifyResponse.self, from: data),
           let address = decoded.ip, !address.isEmpty {
            return address
        }
        // Tolerate a bare text response.
        if let text = String(data: data, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !text.isEmpty, !text.hasPrefix("{") {
            return text
        }
        return nil
    }

    private static func get(_ url: URL, session: URLSession) async -> Data? {
        do {
            let (data, response) = try await session.data(from: url)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                return nil
            }
            return data
        } catch {
            return nil
        }
    }

    /// `"AS3320 Deutsche Telekom AG"` → `"Deutsche Telekom AG"`.
    static func ispName(fromASNOrganisation value: String?) -> String? {
        guard let value, !value.isEmpty else { return nil }
        let parts = value.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
        if parts.count == 2, parts[0].uppercased().hasPrefix("AS"),
           parts[0].dropFirst(2).allSatisfy(\.isNumber) {
            return String(parts[1])
        }
        return value
    }

    // MARK: - Cache

    private static let cache = ResultCache()

    /// Ten-minute in-process memo, process-wide.
    private final class ResultCache: @unchecked Sendable {
        private let lock = NSLock()
        private var entry: (stored: Date, info: PublicNetworkInfo)?

        func value(maxAge: TimeInterval) -> PublicNetworkInfo? {
            lock.lock()
            defer { lock.unlock() }
            guard let entry, Date().timeIntervalSince(entry.stored) < maxAge else { return nil }
            return entry.info
        }

        func store(_ info: PublicNetworkInfo) {
            lock.lock()
            entry = (Date(), info)
            lock.unlock()
        }

        func reset() {
            lock.lock()
            entry = nil
            lock.unlock()
        }
    }

    /// Test hook: forgets the memoised result.
    static func resetCache() {
        cache.reset()
    }

    // MARK: - Wire types

    private struct IPAPIResponse: Decodable {
        let ip: String?
        let org: String?
        let countryName: String?
        let countryCode: String?
        let city: String?
        let asn: String?

        enum CodingKeys: String, CodingKey {
            case ip
            case org
            case countryName = "country_name"
            case countryCode = "country_code"
            case city
            case asn
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            ip = try? container.decodeIfPresent(String.self, forKey: .ip)
            org = try? container.decodeIfPresent(String.self, forKey: .org)
            countryName = try? container.decodeIfPresent(String.self, forKey: .countryName)
            countryCode = try? container.decodeIfPresent(String.self, forKey: .countryCode)
            city = try? container.decodeIfPresent(String.self, forKey: .city)
            asn = try? container.decodeIfPresent(String.self, forKey: .asn)
        }
    }

    private struct IPifyResponse: Decodable {
        let ip: String?

        enum CodingKeys: String, CodingKey { case ip }
    }
}
