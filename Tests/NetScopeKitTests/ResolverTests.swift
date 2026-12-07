import XCTest
@testable import NetScopeKit

// MARK: - Device model tables

final class DeviceModelsTests: XCTestCase {

    func testAppleTVGenerations() {
        XCTAssertEqual(AppleModels.name(for: "AppleTV6,2"), "Apple TV 4K (2nd gen)")
        XCTAssertEqual(AppleModels.name(for: "AppleTV11,1"), "Apple TV 4K (3rd gen)")
        XCTAssertEqual(AppleModels.name(for: "AppleTV14,1"), "Apple TV 4K (4th gen)")
        XCTAssertEqual(AppleModels.name(for: "AppleTV5,3"), "Apple TV HD")
    }

    func testAppleComputersAndPhones() {
        XCTAssertEqual(AppleModels.name(for: "MacBookPro18,3"), "MacBook Pro 14-inch")
        XCTAssertEqual(AppleModels.name(for: "Mac14,2"), "MacBook Air 13-inch (M2, 2022)")
        XCTAssertEqual(AppleModels.name(for: "iMac21,1"), "iMac 24-inch (M1, 2021)")
        XCTAssertEqual(AppleModels.name(for: "iPhone15,2"), "iPhone 15 Pro")
        XCTAssertEqual(AppleModels.name(for: "iPad13,8"), "iPad Pro 12.9-inch (5th gen)")
        XCTAssertEqual(AppleModels.name(for: "Watch6,1"), "Apple Watch Series 6 (40mm)")
        XCTAssertEqual(AppleModels.name(for: "RealityDevice14,1"), "Apple Vision Pro")
        XCTAssertEqual(AppleModels.name(for: "AudioAccessory5,1"), "HomePod mini")
        XCTAssertEqual(AppleModels.name(for: "AudioAccessory6,1"), "HomePod (2nd gen)")
        XCTAssertEqual(AppleModels.name(for: "Macmini9,1"), "Mac mini (M1, 2020)")
    }

    func testTableIsLargeEnough() {
        XCTAssertGreaterThanOrEqual(AppleModels.knownIdentifiers.count, 80,
                                    "the Apple model table must cover at least 80 identifiers")
    }

    func testUnknownIdentifierIsHumanisedButNeverCrashes() {
        XCTAssertNil(AppleModels.name(for: "AppleTV99,9"))
        let display = AppleModels.displayName(for: "AppleTV99,9")
        XCTAssertTrue(display.hasPrefix("Apple TV"), display)
        XCTAssertTrue(display.contains("AppleTV99,9"), display)

        XCTAssertEqual(AppleModels.displayName(for: "MacBookPro99,9"), "MacBook Pro (MacBookPro99,9)")
        XCTAssertEqual(AppleModels.displayName(for: " "), "Unknown Apple device")
        XCTAssertEqual(AppleModels.displayName(for: "SomeRandomDevice"), "Apple device (SomeRandomDevice)")
        XCTAssertEqual(AppleModels.vendorHint(for: "AppleTV99,9"), "Apple")
        XCTAssertNil(AppleModels.vendorHint(for: "Brother HL-L2350DW"))
    }

    func testPrinterNormalisation() {
        XCTAssertEqual(PrinterModels.brandAndModel(fromTY: "Brother HL-L2350DW series"), "Brother HL-L2350DW")
        XCTAssertEqual(PrinterModels.brandAndModel(fromTY: "HP LaserJet M404"), "HP LaserJet M404")
        XCTAssertEqual(PrinterModels.brandAndModel(fromTY: "Canon TR8600 series"), "Canon TR8600")
        XCTAssertEqual(PrinterModels.brandAndModel(fromTY: "EPSON ET-2750 Series"), "Epson ET-2750")
        XCTAssertEqual(PrinterModels.brandAndModel(fromTY: "Hewlett-Packard HP OfficeJet Pro 9010"),
                       "HP HP OfficeJet Pro 9010")
        XCTAssertNil(PrinterModels.brandAndModel(fromTY: "   "))
        XCTAssertEqual(PrinterModels.brandAndModel(fromTY: "MagicPrinter 3000"), "MagicPrinter 3000")
        XCTAssertEqual(PrinterModels.brand(fromTY: "Brother HL-L2350DW series"), "Brother")
    }

    func testCastAndHomeKit() {
        XCTAssertEqual(CastModels.name(forMD: "Chromecast with Google TV"), "Chromecast with Google TV")
        XCTAssertEqual(CastModels.name(forMD: "Chromecast Ultra"), "Chromecast Ultra")
        XCTAssertEqual(CastModels.name(forMD: "Google Nest Mini"), "Google Nest Mini")
        XCTAssertNil(CastModels.name(forMD: "  "))

        XCTAssertEqual(HomeKitCategories.name(for: "5"), "Lightbulb")
        XCTAssertEqual(HomeKitCategories.name(for: "5,6"), "Lightbulb")
        XCTAssertEqual(HomeKitCategories.name(for: "999"), nil)
        XCTAssertEqual(HomeKitCategories.name(for: nil), nil)
    }
}

// MARK: - TXT records

final class TXTRecordsTests: XCTestCase {

    /// Builds a DNS-SD TXT record: length byte + length prefixed key=value items.
    static func txtRecord(_ pairs: [(String, String)]) -> [UInt8] {
        var payload: [UInt8] = []
        for (key, value) in pairs {
            let item = Array("\(key)=\(value)".utf8)
            payload.append(UInt8(item.count))
            payload.append(contentsOf: item)
        }
        return [UInt8(payload.count)] + payload
    }

    func testParseRawTXTRecord() {
        let raw = Self.txtRecord([("deviceid", "AA:BB:CC:DD:EE:FF"),
                                  ("am", "AppleTV6,2"),
                                  ("model", "AppleTV6,2"),
                                  ("srcvers", "220.68")])
        let txt = TXTRecords.parse(raw)
        XCTAssertEqual(txt["am"], "AppleTV6,2")
        XCTAssertEqual(txt["model"], "AppleTV6,2")
        XCTAssertEqual(txt["deviceid"], "AA:BB:CC:DD:EE:FF")
        XCTAssertEqual(TXTRecords.value(txt, "AM"), "AppleTV6,2")
    }

    func testParseToleratesGarbage() {
        XCTAssertEqual(TXTRecords.parse([]), [:])
        XCTAssertEqual(TXTRecords.parse([200, 0x41]), [:])
        XCTAssertEqual(TXTRecords.parse([2, 0x01, 0x02]), [:])
    }

    func testAirPlayAmIdentifiesAppleTV() {
        let txt = ["am": "AppleTV6,2", "model": "AppleTV6,2", "srcvers": "220.68"]
        let identity = ServiceIdentity.identify(serviceType: "_airplay._tcp", txt: txt)
        XCTAssertEqual(identity?.text, "Apple TV 4K (2nd gen)")
        XCTAssertEqual(identity?.vendor, "Apple")
        XCTAssertEqual(identity?.priority, 90)
    }

    func testRaopAndDeviceInfo() {
        let raop = ServiceIdentity.identify(serviceType: "_raop._tcp",
                                            txt: ["am": "AudioAccessory5,1", "ch": "2"])
        XCTAssertEqual(raop?.text, "HomePod mini")

        let deviceInfo = ServiceIdentity.identify(serviceType: "_device-info._tcp",
                                                   txt: ["model": "MacBookPro18,3"])
        XCTAssertEqual(deviceInfo?.text, "MacBook Pro 14-inch")
        XCTAssertEqual(deviceInfo?.priority, 100)
    }

    func testGoogleCastAndHomeKitAndPrinter() {
        let cast = ServiceIdentity.identify(serviceType: "_googlecast._tcp",
                                            txt: ["md": "Chromecast with Google TV", "fn": "Living Room"])
        XCTAssertEqual(cast?.text, "Chromecast with Google TV")
        XCTAssertEqual(cast?.vendor, "Google")
        XCTAssertEqual(cast?.priority, 70)

        let hap = ServiceIdentity.identify(serviceType: "_hap._tcp",
                                           txt: ["md": "Hue Bridge", "ci": "2"])
        XCTAssertEqual(hap?.text, "Hue Bridge · HomeKit Bridge")
        XCTAssertEqual(hap?.priority, 60)

        let printer = ServiceIdentity.identify(serviceType: "_ipp._tcp",
                                               txt: ["ty": "Brother HL-L2350DW series", "usb_MDL": "x"])
        XCTAssertEqual(printer?.text, "Brother HL-L2350DW")
        XCTAssertEqual(printer?.vendor, "Brother")
        XCTAssertEqual(printer?.priority, 50)
    }

    func testUnknownServiceAndEmptyTXT() {
        XCTAssertNil(ServiceIdentity.identify(serviceType: "_ssh._tcp", txt: ["u": "root"]))
        XCTAssertNil(ServiceIdentity.identify(serviceType: "_airplay._tcp", txt: [:]))
        XCTAssertEqual(ServiceIdentity.normaliseType("_airplay._tcp.local."), "_airplay._tcp")
    }

    func testTXTKeyCaseInsensitivity() {
        let identity = ServiceIdentity.identify(serviceType: "_ipp._tcp", txt: ["TY": "Canon TR8600 series"])
        XCTAssertEqual(identity?.text, "Canon TR8600")
    }
}

// MARK: - NetBIOS

final class NetBIOSTests: XCTestCase {

    /// Hand built NBSTAT response: one question, one answer with two name entries.
    static func fixtureResponse(transactionID: UInt16) -> [UInt8] {
        func be16(_ value: UInt16) -> [UInt8] {
            [UInt8(value >> 8), UInt8(value & 0xFF)]
        }
        var bytes: [UInt8] = []
        bytes += be16(transactionID)
        bytes += be16(0x8400)       // response, authoritative
        bytes += be16(1)            // QDCOUNT
        bytes += be16(1)            // ANCOUNT
        bytes += be16(0)            // NSCOUNT
        bytes += be16(0)            // ARCOUNT

        // Question: encoded '*' + 15 NULs, QTYPE NBSTAT, QCLASS IN (reuse the query tail)
        bytes += NetBIOSNameService.queryPacket(transactionID: 0).dropFirst(12)

        // Answer: name pointer to offset 12, NBSTAT, IN, ttl 0, rdata with two entries
        func entry(_ name: String, suffix: UInt8, group: Bool) -> [UInt8] {
            var padded = Array(name.utf8)
            while padded.count < 15 { padded.append(0x20) }
            padded = Array(padded.prefix(15))
            var result = padded
            result.append(suffix)
            result += be16(group ? 0x8000 : 0x0000)
            return result
        }

        var rdata: [UInt8] = [0x02]
        rdata += entry("WORKSTATION", suffix: 0x00, group: false)
        rdata += entry("WORKGROUP", suffix: 0x00, group: true)

        bytes += [0xC0, 0x0C]
        bytes += be16(0x0021)
        bytes += be16(0x0001)
        bytes += [0, 0, 0, 0]            // TTL (32 bit)
        bytes += be16(UInt16(rdata.count))
        bytes += rdata
        return bytes
    }

    func testQueryPacketLayout() {
        let packet = NetBIOSNameService.queryPacket(transactionID: 0x1234)
        XCTAssertEqual(Array(packet.prefix(2)), [0x12, 0x34])
        XCTAssertEqual(Array(packet[4..<6]), [0x00, 0x01])       // QDCOUNT
        XCTAssertEqual(packet[12], 0x20)                          // label length
        // "*" (0x2A) encodes as 'C' 'K'
        XCTAssertEqual(packet[13], 0x43)
        XCTAssertEqual(packet[14], 0x4B)
        XCTAssertEqual(Array(packet[45..<48]), [0x00, 0x00, 0x21]) // root + QTYPE
        XCTAssertEqual(Array(packet[48..<50]), [0x00, 0x01])       // QCLASS
        XCTAssertEqual(packet.count, 50)
    }

    func testParseFixtureResponse() throws {
        let bytes = Self.fixtureResponse(transactionID: 0xABCD)
        let names = try XCTUnwrap(NetBIOSNameService.parseResponse(bytes))
        XCTAssertEqual(names.workstation, "WORKSTATION")
        XCTAssertEqual(names.workgroup, "WORKGROUP")
        XCTAssertEqual(names.entries.count, 2)
        XCTAssertEqual(names.entries[0].suffix, 0x00)
        XCTAssertFalse(names.entries[0].isGroup)
        XCTAssertTrue(names.entries[1].isGroup)
    }

    func testParseRejectsShortAndGarbagePackets() {
        XCTAssertNil(NetBIOSNameService.parseResponse([]))
        XCTAssertNil(NetBIOSNameService.parseResponse([0, 1, 2, 3]))
        XCTAssertNil(NetBIOSNameService.parseResponse(Array(repeating: 0xFF, count: 40)))
    }

    func testWorkstationFallsBackToFileServerSuffix() {
        let entries = [NetBIOSNameEntry(name: "FILESRV", suffix: 0x20, isGroup: false),
                       NetBIOSNameEntry(name: "GROUP", suffix: 0x00, isGroup: true)]
        let names = NetBIOSNameService.names(from: entries)
        XCTAssertEqual(names.workstation, "FILESRV")
        XCTAssertEqual(names.workgroup, "GROUP")
    }

    func testQueryRejectsNonIPv4Address() async {
        let names = await NetBIOSNameService.query(address: "fe80::1", timeout: 0.1)
        XCTAssertNil(names)
    }
}

// MARK: - Reverse DNS cleaning

final class ReverseDNSTests: XCTestCase {

    func testStripsTrailingDot() {
        XCTAssertEqual(ReverseDNS.clean("router.local.", address: "192.168.0.1"), "router.local")
        XCTAssertEqual(ReverseDNS.clean("host.example.com.", address: "10.0.0.2"), "host.example.com")
    }

    func testRejectsPlaceholders() {
        XCTAssertNil(ReverseDNS.clean(nil, address: "10.0.0.1"))
        XCTAssertNil(ReverseDNS.clean("", address: "10.0.0.1"))
        XCTAssertNil(ReverseDNS.clean("unknown", address: "10.0.0.1"))
        XCTAssertNil(ReverseDNS.clean("unknown-192-168-0-1", address: "192.168.0.1"))
        XCTAssertNil(ReverseDNS.clean("localhost", address: "127.0.0.1"))
        XCTAssertNil(ReverseDNS.clean("local", address: "10.0.0.1"))
        XCTAssertNil(ReverseDNS.clean("192.168.0.1", address: "192.168.0.1"))
        XCTAssertNil(ReverseDNS.clean("fe80::1", address: "fe80::1"))
    }

    func testAcceptsShortHostNames() {
        XCTAssertEqual(ReverseDNS.clean("appletv", address: "192.168.0.42"), "appletv")
    }

    func testLookupTimesOutAndReturnsNilForLoopback() async {
        // 127.0.0.1 resolves to "localhost", which the cleaner rejects.
        let name = await ReverseDNS.lookup(address: "127.0.0.1", timeout: 1.0)
        XCTAssertNil(name)
    }
}

// MARK: - Merge

final class NameResolverMergeTests: XCTestCase {

    func testMergePrefersHighestPriorityService() {
        let records = [
            BonjourRecord(serviceType: "_raop._tcp", name: "AA:BB:CC:DD:EE:FF@Living Room",
                          hostname: "Apple-TV.local.", port: 5000,
                          txt: ["am": "AppleTV6,2"], addresses: []),
            BonjourRecord(serviceType: "_airplay._tcp", name: "Living Room",
                          hostname: "Apple-TV.local.", port: 7000,
                          txt: ["am": "AppleTV6,2"], addresses: ["192.168.0.42"]),
            BonjourRecord(serviceType: "_device-info._tcp", name: "Living Room",
                          hostname: "Apple-TV.local.", port: 0,
                          txt: ["model": "AppleTV6,2"], addresses: ["192.168.0.42"]),
        ]
        let seeds = ["192.168.0.42": HostResolution(address: "192.168.0.42")]
        let merged = NameResolver.merge(records: records, into: seeds)
        let resolution = merged["192.168.0.42"]
        XCTAssertEqual(resolution?.identification, "Apple TV 4K (2nd gen)")
        XCTAssertEqual(resolution?.vendorHint, "Apple")
        XCTAssertEqual(resolution?.mdnsName, "Apple-TV.local")
        XCTAssertEqual(resolution?.services, ["_airplay._tcp", "_device-info._tcp", "_raop._tcp"])
    }

    func testMergeKeepsSeedAndCapsServices() {
        var seed = HostResolution(address: "192.168.0.7")
        seed.dnsName = "printer.example"
        seed.smbName = "PRINTSRV"
        let types = ["_ipp._tcp", "_ipps._tcp", "_printer._tcp", "_pdl-datastream._tcp",
                     "_http._tcp", "_https._tcp", "_ssh._tcp", "_airplay._tcp"]
        let records = types.map { type in
            BonjourRecord(serviceType: type, name: "Printer", hostname: "Printer.local.",
                          txt: type.hasPrefix("_ipp") || type.hasPrefix("_printer")
                              ? ["ty": "HP LaserJet M404"]
                              : [:],
                          addresses: ["192.168.0.7"])
        }
        let merged = NameResolver.merge(records: records, into: ["192.168.0.7": seed])
        let resolution = try? XCTUnwrap(merged["192.168.0.7"])
        XCTAssertEqual(resolution?.services.count, 6)
        XCTAssertEqual(resolution?.services, resolution?.services.sorted())
        XCTAssertEqual(resolution?.smbName, "PRINTSRV")
        XCTAssertEqual(resolution?.identification, "HP LaserJet M404")
    }

    func testMergeDoesNotOverrideIdentificationWithoutRecords() {
        var seed = HostResolution(address: "192.168.0.9")
        seed.identification = "Someone"
        let merged = NameResolver.merge(records: [], into: ["192.168.0.9": seed])
        XCTAssertEqual(merged["192.168.0.9"]?.identification, "Someone")
    }
}

// MARK: - Resolver actor

final class NameResolverTests: XCTestCase {

    func testLocalComputerNameIsNotEmpty() {
        XCTAssertFalse(NameResolver.localComputerName().isEmpty)
    }

    func testResolveEmptyHostList() async {
        let resolver = NameResolver(bonjourTimeout: 0.4)
        let result = await resolver.resolve(hosts: [], interfaceName: nil)
        XCTAssertTrue(result.isEmpty)
    }

    func testResolveOneReturnsEntryKeyedByAddress() async {
        let resolver = NameResolver(bonjourTimeout: 0.5)
        let resolution = await resolver.resolveOne(address: "127.0.0.1", interfaceName: nil)
        XCTAssertEqual(resolution.address, "127.0.0.1")
    }

    func testResolveIPv6Key() async {
        let resolver = NameResolver(bonjourTimeout: 0.4)
        let host = NetworkHost(ipv6Global: "::1")
        let result = await resolver.resolve(hosts: [host], interfaceName: nil)
        XCTAssertNotNil(result["::1"])
    }
}

// MARK: - Cancellation

final class BonjourCancellationTests: XCTestCase {

    /// A 5 s browse must return promptly when its task is cancelled.
    func testBrowseCancellationIsPrompt() async throws {
        let task = Task { await BonjourNDI.browse(types: ["_airplay._tcp"], timeout: 5.0) }
        try await Task.sleep(nanoseconds: 250_000_000)
        let cancelledAt = Date()
        task.cancel()
        _ = await task.value
        let elapsed = Date().timeIntervalSince(cancelledAt)
        XCTAssertLessThan(elapsed, 1.5, "cancelled browse took \(elapsed)s")
    }
}

// MARK: - Live smoke test

final class LiveBonjourSmokeTests: XCTestCase {

    /// Real Bonjour browse on this host. Skips (rather than fails) when nothing is advertised,
    /// which is the case on isolated networks and CI.
    func testLocalBonjourSmoke() async throws {
        let started = Date()
        let records = await BonjourNDI.browse(timeout: 3.0)
        let elapsed = Date().timeIntervalSince(started)
        XCTAssertLessThan(elapsed, 6.0, "browse must respect its deadline")

        if records.isEmpty {
            throw XCTSkip("No Bonjour services answered within 3 s on this host")
        }

        var summary: [String] = []
        for record in records.prefix(12) {
            let identity = ServiceIdentity.identify(serviceType: record.serviceType, txt: record.txt)
            summary.append("\(record.serviceType) '\(record.name)' host=\(record.hostname ?? "-") "
                           + "addrs=\(record.addresses.joined(separator: ",")) "
                           + "ident=\(identity?.text ?? "-")")
        }
        print("LIVE BONJOUR: \(records.count) records in \(String(format: "%.2f", elapsed))s")
        for line in summary { print("  " + line) }

        XCTAssertFalse(records.isEmpty)
        let types = Set(records.map(\.serviceType))
        print("LIVE BONJOUR services: \(types.sorted().joined(separator: " "))")
    }
}
