import XCTest
@testable import NetScopeKit

final class SearchQueryTests: XCTestCase {

    private func host(_ configure: (inout NetworkHost) -> Void = { _ in }) -> NetworkHost {
        var host = NetworkHost(ipv4: "192.168.0.42",
                               mac: "74:42:7F:68:64:C3",
                               name: "Living Room TV",
                               dnsName: "appletv.lan",
                               mdnsName: "Apple TV",
                               smbName: "APPLETV",
                               smbDomain: "WORKGROUP",
                               vendor: "AVM Audiovisuelles",
                               identification: "Apple TV 4K",
                               openPorts: [80, 443, 7000],
                               comments: "Wohnzimmer, über dem Sofa")
        configure(&host)
        return host
    }

    func testEmptyQueryMatchesEverything() {
        let query = SearchQuery("")
        XCTAssertTrue(query.isEmpty)
        XCTAssertTrue(query.matches(host()))
        XCTAssertTrue(SearchQuery("   ").isEmpty)
    }

    func testSimpleTermsAreConjunctive() {
        let query = SearchQuery("apple 4k")
        XCTAssertFalse(query.isEmpty)
        XCTAssertEqual(query.requiredTerms, ["apple", "4k"])
        XCTAssertTrue(query.matches(host()))
        XCTAssertFalse(SearchQuery("apple toaster").matches(host()))
    }

    func testExclusion() {
        let query = SearchQuery("apple -toaster")
        XCTAssertEqual(query.requiredTerms, ["apple"])
        XCTAssertEqual(query.excludedTerms, ["toaster"])
        XCTAssertTrue(query.matches(host()))

        let excluded = SearchQuery("-apple")
        XCTAssertTrue(excluded.requiredTerms.isEmpty)
        XCTAssertFalse(excluded.matches(host()), "host mentions Apple everywhere")
    }

    func testQuotedPhrase() {
        let phrase = SearchQuery("\"living room\"")
        XCTAssertEqual(phrase.requiredTerms, ["living room"])
        XCTAssertTrue(phrase.matches(host()))

        let wrongOrder = SearchQuery("\"room living\"")
        XCTAssertFalse(wrongOrder.matches(host()))
    }

    func testQuotedExclusion() {
        let query = SearchQuery("appletv -\"living room\"")
        XCTAssertEqual(query.excludedTerms, ["living room"])
        XCTAssertFalse(query.matches(host()))
    }

    func testMACMatching() {
        XCTAssertTrue(SearchQuery("74:42:7f").matches(host()))
        XCTAssertTrue(SearchQuery("74427f").matches(host()))
        XCTAssertFalse(SearchQuery("aabbcc").matches(host()))
    }

    func testPortMatching() {
        XCTAssertTrue(SearchQuery("443").matches(host()))
        XCTAssertTrue(SearchQuery("7000").matches(host()))
        XCTAssertFalse(SearchQuery("8080").matches(host()))
    }

    func testAddressAndVendorMatching() {
        XCTAssertTrue(SearchQuery("192.168.0").matches(host()))
        XCTAssertTrue(SearchQuery("avm").matches(host()))
        XCTAssertTrue(SearchQuery("wohnzimmer").matches(host()))
        XCTAssertTrue(SearchQuery("WORKGROUP").matches(host()))
    }

    func testDiacriticAndCaseInsensitive() {
        XCTAssertTrue(SearchQuery("ÜBER").matches(host()))
        XCTAssertTrue(SearchQuery("uber").matches(host()))
        XCTAssertTrue(SearchQuery("LIVING ROOM").matches(host()))
    }

    func testUnterminatedQuoteIsTolerated() {
        let query = SearchQuery("\"living room")
        XCTAssertEqual(query.requiredTerms, ["living room"])
    }

    func testEquatable() {
        XCTAssertEqual(SearchQuery("a -b"), SearchQuery("a -b"))
        XCTAssertNotEqual(SearchQuery("a"), SearchQuery("b"))
    }
}
