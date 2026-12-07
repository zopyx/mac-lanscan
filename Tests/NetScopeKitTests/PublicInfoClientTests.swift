import XCTest
@testable import NetScopeKit

final class PublicInfoClientTests: XCTestCase {

    override func setUp() {
        super.setUp()
        PublicInfoClient.resetCache()
        StubURLProtocol.reset()
    }

    override func tearDown() {
        StubURLProtocol.reset()
        PublicInfoClient.resetCache()
        super.tearDown()
    }

    private func client() -> PublicInfoClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        return PublicInfoClient(sessionConfiguration: configuration, timeout: 3)
    }

    func testMergesBothEndpoints() async {
        StubURLProtocol.responder = { request in
            switch request.url?.host {
            case "ipapi.co":
                return StubURLProtocol.response(for: request, json: """
                {
                  "ip": "203.0.113.9",
                  "city": "Berlin",
                  "country_name": "Germany",
                  "country_code": "DE",
                  "org": "AS3320 Deutsche Telekom AG",
                  "asn": "AS3320"
                }
                """)
            case "api64.ipify.org":
                return StubURLProtocol.response(for: request, json: #"{"ip":"2001:db8::5"}"#)
            default:
                return StubURLProtocol.response(for: request, status: 404, json: "{}")
            }
        }

        let info = await client().fetch()
        XCTAssertEqual(info?.ipv4, "203.0.113.9")
        XCTAssertEqual(info?.ipv6, "2001:db8::5")
        XCTAssertEqual(info?.country, "Germany")
        XCTAssertEqual(info?.countryCode, "DE")
        XCTAssertEqual(info?.city, "Berlin")
        XCTAssertEqual(info?.asn, "AS3320")
        XCTAssertEqual(info?.organization, "AS3320 Deutsche Telekom AG")
        XCTAssertEqual(info?.isp, "Deutsche Telekom AG")
    }

    func testIPv4FromIPifyFillsMissingIPv4() async {
        StubURLProtocol.responder = { request in
            if request.url?.host == "ipapi.co" {
                return StubURLProtocol.response(for: request, status: 500, json: "{}")
            }
            return StubURLProtocol.response(for: request, json: #"{"ip":"198.51.100.7"}"#)
        }
        let info = await client().fetch()
        XCTAssertEqual(info?.ipv4, "198.51.100.7")
        XCTAssertNil(info?.ipv6)
    }

    func testOnlyIPAPISucceeds() async {
        StubURLProtocol.responder = { request in
            if request.url?.host == "ipapi.co" {
                return StubURLProtocol.response(for: request, json: """
                {"ip":"192.0.2.44","city":"Hamburg","country_name":"Germany",
                 "country_code":"DE","org":"Example ISP","asn":"AS64500"}
                """)
            }
            return StubURLProtocol.response(for: request, status: 503, json: "{}")
        }
        let info = await client().fetch()
        XCTAssertEqual(info?.ipv4, "192.0.2.44")
        XCTAssertEqual(info?.isp, "Example ISP")
        XCTAssertNil(info?.ipv6)
    }

    func testBothFailReturnsNil() async {
        StubURLProtocol.responder = { request in
            StubURLProtocol.response(for: request, status: 500, json: "not json")
        }
        let info = await client().fetch()
        XCTAssertNil(info)
    }

    func testGarbageBodyFromBothReturnsNil() async {
        StubURLProtocol.responder = { request in
            StubURLProtocol.response(for: request, json: "{\"unexpected\": true}")
        }
        let info = await client().fetch()
        XCTAssertNil(info)
    }

    func testSuccessfulResultIsCached() async {
        let counter = Counter()
        StubURLProtocol.responder = { request in
            counter.increment()
            if request.url?.host == "ipapi.co" {
                return StubURLProtocol.response(for: request, json: """
                {"ip":"203.0.113.10","country_name":"Germany","country_code":"DE","org":"AS1 X","asn":"AS1"}
                """)
            }
            return StubURLProtocol.response(for: request, json: #"{"ip":"2001:db8::6"}"#)
        }

        let shared = client()
        let first = await shared.fetch()
        XCTAssertNotNil(first)
        let requestsAfterFirst = counter.value
        XCTAssertEqual(requestsAfterFirst, 2)

        let second = await shared.fetch()
        XCTAssertEqual(second, first)
        XCTAssertEqual(counter.value, requestsAfterFirst, "a second fetch within 10 minutes must not hit the network")
    }

    func testISPNameParsing() {
        XCTAssertEqual(PublicInfoClient.ispName(fromASNOrganisation: "AS3320 Deutsche Telekom AG"),
                       "Deutsche Telekom AG")
        XCTAssertEqual(PublicInfoClient.ispName(fromASNOrganisation: "Example ISP"), "Example ISP")
        XCTAssertNil(PublicInfoClient.ispName(fromASNOrganisation: nil))
        XCTAssertNil(PublicInfoClient.ispName(fromASNOrganisation: ""))
        XCTAssertEqual(PublicInfoClient.ispName(fromASNOrganisation: "ASDF not an asn"), "ASDF not an asn")
    }
}

// MARK: - Stubs

private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    func increment() {
        lock.lock()
        count += 1
        lock.unlock()
    }

    var value: Int {
        lock.lock()
        defer { lock.unlock() }
        return count
    }
}

final class StubURLProtocol: URLProtocol {

    nonisolated(unsafe) static var responder: ((URLRequest) -> (Int, Data))?

    static func reset() { responder = nil }

    static func response(for request: URLRequest, status: Int = 200, json: String) -> (Int, Data) {
        (status, Data(json.utf8))
    }

    override class func canInit(with request: URLRequest) -> Bool { true }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let responder = StubURLProtocol.responder else {
            client?.urlProtocol(self, didFailWithError: URLError(.unknown))
            return
        }
        let (status, data) = responder(request)
        guard let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        let response = HTTPURLResponse(url: url, statusCode: status,
                                       httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Type": "application/json"])
        if let response {
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        }
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
