import XCTest
@testable import NetScopeKit

final class HostStoreTests: XCTestCase {

    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("NetScopeTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let directory, FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.removeItem(at: directory)
        }
    }

    private var stateURL: URL { directory.appendingPathComponent("state.json") }

    func testRoundTripSurvivesNewInstance() async throws {
        let host = NetworkHost(ipv4: "10.0.0.5", mac: "3C:22:FB:11:22:33", ping: .online)
        let store = HostStore(directory: directory)
        await store.setName("Raspberry Pi", for: host)
        await store.setComments("Garage", for: host)
        await store.touch(host)

        XCTAssertTrue(FileManager.default.fileExists(atPath: stateURL.path), "state.json must exist after a write")

        let reopened = HostStore(directory: directory)
        let annotation = await reopened.annotation(for: host.id)
        XCTAssertEqual(annotation?.name, "Raspberry Pi")
        XCTAssertEqual(annotation?.comments, "Garage")
        XCTAssertNotNil(annotation?.firstSeen)
        XCTAssertNotNil(annotation?.lastSeen)

        let applied = await reopened.apply(to: host)
        XCTAssertEqual(applied.name, "Raspberry Pi")
        XCTAssertEqual(applied.comments, "Garage")
    }

    func testIPKeyedAnnotationIsFoundAfterMACIsLearned() async throws {
        let withoutMAC = NetworkHost(ipv4: "10.0.0.7")
        let store = HostStore(directory: directory)
        await store.setName("NAS", for: withoutMAC)
        let ipKeyed = await store.annotation(for: "ipv4:10.0.0.7")
        XCTAssertEqual(ipKeyed?.name, "NAS")

        let withMAC = NetworkHost(ipv4: "10.0.0.7", mac: "3C:22:FB:AA:BB:CC")
        let applied = await store.apply(to: withMAC)
        XCTAssertEqual(applied.name, "NAS", "annotation written under the IPv4 key must still be found")

        await store.setComments("RAID", for: withMAC)
        let migrated = await store.annotation(for: withMAC.id)
        XCTAssertEqual(migrated?.name, "NAS")
        XCTAssertEqual(migrated?.comments, "RAID")
        let oldKey = await store.annotation(for: "ipv4:10.0.0.7")
        XCTAssertNil(oldKey, "the entry moves to the MAC key on the next write")
    }

    func testToleratesUnknownFieldsAndMissingValues() async throws {
        let json = """
        {
          "schemaVersion": 99,
          "annotations": {
            "ipv4:10.0.0.9": { "name": "Drucker", "futureFlag": true, "lastHeardVia": "teleport" },
            "mac:3C:22:FB:00:00:01": { "comments": "nur Kommentar", "unknown": [1,2,3] },
            "bogus": "not an annotation"
          },
          "ranges": [ { "id": "not-a-uuid", "name": "kaputt" } ],
          "lastConfiguration": { "interfaceName": "en0" },
          "brandNewTopLevelKey": { "a": 1 }
        }
        """
        try Data(json.utf8).write(to: stateURL)

        let store = HostStore(directory: directory)
        let annotations = await store.allAnnotations()
        XCTAssertEqual(annotations["ipv4:10.0.0.9"]?.name, "Drucker")
        XCTAssertEqual(annotations["ipv4:10.0.0.9"]?.lastHeardVia, LastHeardVia.none,
                       "unknown enum value falls back to .none")
        XCTAssertEqual(annotations["mac:3C:22:FB:00:00:01"]?.comments, "nur Kommentar")
        XCTAssertEqual(annotations.count, 2)

        let ranges = await store.savedRanges()
        XCTAssertEqual(ranges, [], "undecodable ranges are dropped instead of crashing")
        let config = await store.lastConfiguration()
        XCTAssertEqual(config?.interfaceName, "en0")

        // A write after the tolerant load keeps working.
        await store.setName("Drucker 2", for: NetworkHost(ipv4: "10.0.0.9"))
        let reloaded = HostStore(directory: directory)
        let renamed = await reloaded.annotation(for: "ipv4:10.0.0.9")
        XCTAssertEqual(renamed?.name, "Drucker 2")
    }

    func testCorruptFileIsBackedUpAndIgnored() async throws {
        try Data("{ this is not json".utf8).write(to: stateURL)
        let store = HostStore(directory: directory)
        await store.setName("X", for: NetworkHost(ipv4: "10.0.0.11"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: directory.appendingPathComponent("state.corrupt.json").path))
        let annotation = await store.annotation(for: "ipv4:10.0.0.11")
        XCTAssertEqual(annotation?.name, "X")
    }

    func testSavedRangesAndConfiguration() async throws {
        let store = HostStore(directory: directory)
        let config = ScanConfiguration(startAddress: "192.168.0.1", endAddress: "192.168.0.254",
                                       portPreset: .top1000)
        let range = await store.saveRange(named: "Büro", configuration: config)
        let count = await store.savedRanges().count
        XCTAssertEqual(count, 1)

        await store.saveConfiguration(config)
        let stored = await store.lastConfiguration()
        XCTAssertEqual(stored, config)

        let reopened = HostStore(directory: directory)
        let ranges = await reopened.savedRanges()
        XCTAssertEqual(ranges.first?.name, "Büro")
        XCTAssertEqual(ranges.first?.id, range.id)
        let reopenedConfig = await reopened.lastConfiguration()
        XCTAssertEqual(reopenedConfig, config)

        await reopened.deleteRange(id: range.id)
        let remaining = await reopened.savedRanges()
        XCTAssertEqual(remaining, [])
    }

    func testClearAllRemovesEverything() async throws {
        let store = HostStore(directory: directory)
        let host = NetworkHost(ipv4: "10.0.0.12", mac: "3C:22:FB:12:34:56")
        await store.setName("Temp", for: host)
        await store.saveRange(named: "R", configuration: ScanConfiguration())
        await store.clearAll()

        let annotations = await store.allAnnotations()
        XCTAssertTrue(annotations.isEmpty)
        let ranges = await store.savedRanges()
        XCTAssertEqual(ranges, [])
        let config = await store.lastConfiguration()
        XCTAssertNil(config)
    }

    func testTouchDoesNotOverwriteUserName() async throws {
        let host = NetworkHost(ipv4: "10.0.0.13", mac: "3C:22:FB:13:13:13", name: "Discovered",
                               lastHeardVia: .arp)
        let store = HostStore(directory: directory)
        await store.setName("Custom", for: host)
        await store.touch(host)

        let annotation = await store.annotation(for: host.id)
        XCTAssertEqual(annotation?.name, "Custom")
        XCTAssertEqual(annotation?.lastHeardVia, .arp)
        XCTAssertNotNil(annotation?.lastSeen)
    }

    func testConcurrentWritesKeepOneFile() async throws {
        let store = HostStore(directory: directory)
        await withTaskGroup(of: Void.self) { group in
            for index in 0..<50 {
                group.addTask {
                    await store.setName("host-\(index)", for: NetworkHost(ipv4: "10.0.9.\(index)"))
                }
            }
        }
        let annotations = await store.allAnnotations()
        XCTAssertEqual(annotations.count, 50)
        let files = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        XCTAssertEqual(files.filter { $0.hasSuffix(".tmp") }, [], "temporary files must not be left behind")
        XCTAssertTrue(files.contains("state.json"))
    }
}
