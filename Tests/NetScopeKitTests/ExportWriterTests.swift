import XCTest
@testable import NetScopeKit

final class ExportWriterTests: XCTestCase {

    private func host() -> NetworkHost {
        NetworkHost(ipv4: "192.168.0.42",
                    ipv6LinkLocal: "fe80::1c8f:2dff:fe0a:1234%en0",
                    mac: "74:42:7F:68:64:C3",
                    name: "Wohnzimmer TV",
                    dnsName: "appletv.lan",
                    mdnsName: "Apple TV",
                    smbName: "APPLETV",
                    smbDomain: "WORKGROUP",
                    vendor: "AVM Audiovisuelles",
                    identification: "Apple TV 4K",
                    ping: .noPing,
                    openPorts: [80, 443, 7000],
                    comments: "Line1, \"quoted\"\nLine2 | pipe",
                    lastSeen: Date(timeIntervalSince1970: 1_700_000_000))
    }

    func testHeaderOrderAndLineEndings() {
        let text = ExportWriter.write(hosts: [host()], columns: ExportColumn.all, format: .csv)
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        XCTAssertFalse(lines.isEmpty)
        XCTAssertEqual(lines[0], "IPv4,IPv6 local,IPv6 global,MAC,Hostname,Ping,Vendor,Identification,Ports,Last seen,Comments,DNS name,mDNS name,SMB name,SMB domain")
        XCTAssertFalse(text.contains("\r"))
        XCTAssertTrue(text.hasSuffix("\n"))
    }

    func testColumnOrderFollowsRequest() {
        let text = ExportWriter.write(hosts: [host()], columns: [.mac, .ipv4], format: .csv)
        XCTAssertEqual(text, "MAC,IPv4\n74:42:7F:68:64:C3,192.168.0.42\n")
    }

    func testRFC4180Quoting() {
        let text = ExportWriter.write(hosts: [host()], columns: [.comments], format: .csv)
        XCTAssertEqual(text, "Comments\n\"Line1, \"\"quoted\"\"\nLine2 | pipe\"\n")
    }

    func testPSVDelimiter() {
        let text = ExportWriter.write(hosts: [host()], columns: [.comments], format: .psv)
        XCTAssertTrue(text.hasPrefix("Comments\n"))
        XCTAssertTrue(text.contains("\"Line1, \"\"quoted\"\"\nLine2 | pipe\""), "pipe must be quoted in PSV")

        let simple = ExportWriter.write(hosts: [host()], columns: [.ipv4, .hostname], format: .psv)
        XCTAssertEqual(simple, "IPv4|Hostname\n192.168.0.42|Wohnzimmer TV\n")
    }

    func testTSVDelimiter() {
        let text = ExportWriter.write(hosts: [host()], columns: [.ipv4, .hostname], format: .tsv)
        XCTAssertEqual(text, "IPv4\tHostname\n192.168.0.42\tWohnzimmer TV\n")
    }

    func testQuotesInsideValueAreDoubled() {
        var h = host()
        h.comments = "say \"hello\""
        let text = ExportWriter.write(hosts: [h], columns: [.comments], format: .csv)
        XCTAssertEqual(text, "Comments\n\"say \"\"hello\"\"\"\n")
    }

    func testPingHumanTextAndEmptyFields() {
        var h = NetworkHost(ping: .online)
        h.ping = .unknown
        let text = ExportWriter.write(hosts: [h, host()], columns: [.ping, .vendor, .ports, .lastSeen], format: .csv)
        let rows = text.split(separator: "\n")
        XCTAssertEqual(rows[1], "Unknown,,,")
        XCTAssertEqual(rows[2], "No ping (present),AVM Audiovisuelles,\"80, 443, 7000\",2023-11-14T22:13:20Z")
    }

    func testUnknownColumnIdExportsEmpty() {
        let column = ExportColumn(id: "future", title: "Future")
        let text = ExportWriter.write(hosts: [host()], columns: [column], format: .csv)
        XCTAssertEqual(text, "Future\n\n")
    }

    func testNoHostsStillWritesHeader() {
        let text = ExportWriter.write(hosts: [], columns: [.ipv4], format: .csv)
        XCTAssertEqual(text, "IPv4\n")
    }

    func testFormatDelimiters() {
        XCTAssertEqual(ExportFormat.csv.delimiter, ",")
        XCTAssertEqual(ExportFormat.tsv.delimiter, "\t")
        XCTAssertEqual(ExportFormat.psv.delimiter, "|")
        XCTAssertEqual(ExportFormat.allCases, [.csv, .tsv, .psv])
    }
}
