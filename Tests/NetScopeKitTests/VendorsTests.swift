import XCTest
@testable import NetScopeKit

final class VendorsTests: XCTestCase {

    func testLoadsRealResource() async {
        let vendors = Vendors()
        let state = await vendors.loadState()
        guard case .loaded(let count) = state else {
            return XCTFail("oui.json did not load: \(state)")
        }
        XCTAssertGreaterThan(count, 40_000, "the full IEEE table has 40647 prefixes")
        let url = Vendors.resourceURL()
        XCTAssertNotNil(url, "resource must be reachable through Bundle.module")
        XCTAssertEqual(url?.lastPathComponent, "oui.json")
        XCTAssertFalse(url?.path.contains("/Resources/Resources/") ?? true,
                       "the .copy resource lands at the bundle root, not in a Resources/ subdirectory")
        XCTAssertTrue(FileManager.default.fileExists(atPath: url?.path ?? ""))
    }

    func testKnownPrefixResolves() async {
        let vendors = Vendors()
        let avm = await vendors.vendor(forMAC: "74:42:7F:68:64:C3")
        XCTAssertEqual(avm, "AVM Audiovisuelles Marketing und Computersysteme GmbH")

        let apple = await vendors.vendor(forMAC: "3c:22:fb:00:11:22")
        XCTAssertEqual(apple, "Apple, Inc.")
    }

    func testLocallyAdministeredReturnsNil() async {
        let vendors = Vendors()
        // Bit 1 of the first octet marks a randomised address.
        let randomised = await vendors.vendor(forMAC: "02:00:5E:00:53:01")
        XCTAssertNil(randomised)
        let local = await vendors.vendor(forMAC: "AA:BB:CC:DD:EE:FF")
        XCTAssertNil(local)
    }

    func testMalformedAndUnknownInputs() async {
        let vendors = Vendors()
        let none = await vendors.vendor(forMAC: nil)
        XCTAssertNil(none)
        let empty = await vendors.vendor(forMAC: "")
        XCTAssertNil(empty)
        let garbage = await vendors.vendor(forMAC: "not-a-mac")
        XCTAssertNil(garbage)
        let unknown = await vendors.vendor(forMAC: "04:99:99:00:53:01")
        XCTAssertNil(unknown, "uni-cast, globally administered but unassigned prefix")
    }

    func testSuggestionsPreferPrefixMatches() async {
        let vendors = Vendors()
        let suggestions = await vendors.suggestions(for: "apple", limit: 5)
        XCTAssertFalse(suggestions.isEmpty)
        XCTAssertEqual(suggestions.first, "Apple, Inc.")
        XCTAssertLessThanOrEqual(suggestions.count, 5)

        let containing = await vendors.suggestions(for: "audiovisuelles", limit: 5)
        XCTAssertEqual(containing.first, "AVM Audiovisuelles Marketing und Computersysteme GmbH")

        let caseInsensitive = await vendors.suggestions(for: "CISCO", limit: 3)
        XCTAssertFalse(caseInsensitive.isEmpty)
        XCTAssertTrue(caseInsensitive.allSatisfy { $0.lowercased().hasPrefix("cisco") })

        let empty = await vendors.suggestions(for: "", limit: 5)
        XCTAssertEqual(empty, [])
        let nothing = await vendors.suggestions(for: "zzzzzzzz", limit: 5)
        XCTAssertEqual(nothing, [])
    }

    func testSharedInstanceIsStable() async {
        let a = Vendors.shared
        let b = Vendors.shared
        XCTAssertTrue(a === b)
        let state = await a.loadState()
        if case .loaded = state {} else { XCTFail("shared instance must load") }
    }
}
