import Foundation
import XCTest
@testable import Funraid

@MainActor
final class NetworkServicesTests: XCTestCase {
    private let profile = try! ServerProfile(address: "https://tower.example:8443", apiKey: "test-key")

    func testInterfaceStateMapping() {
        let states: [(String, NetworkServiceStatus?)] = [
            (" UP ", .up), ("down", .down), ("dormant", .dormant), ("testing", .testing),
            ("notpresent", .notPresent), ("LOWERLAYERDOWN", .lowerLayerDown),
            ("unknown", .unknown), ("other", nil), ("", nil)
        ]
        for (raw, expected) in states {
            XCTAssertEqual(NetworkServiceStatus(interfaceState: raw), expected)
        }
    }

    func testRequestsUseSameKeyAndMapBothListsSeparately() async throws {
        let client = client(with: [
            .init(200, """
                {"data":{"networkInterfaces":[
                  {"id":"2","name":"eth10","operstate":"up"},
                  {"id":"1","name":"eth2","operstate":" UP "},
                  {"id":"1","name":"Duplicate","operstate":"down"},
                  {"id":"0","name":"loop","operstate":43},
                  {"id":" ","name":"Invalid ID"},{"id":"no-name"},42,null
                ]},"errors":[{"path":["networkInterfaces",0,"operstate"]}]}
                """),
            .init(200, """
                {"data":{"services":[
                  {"id":"a","name":"dynamic-remote-access","online":true},
                  {"id":"b","name":"dynamic-remote-access","online":false},
                  {"id":"c","name":"unraid-api","online":true},
                  {"id":"d","name":"Zed Service","online":false},
                  {"id":"e","name":"Bad Flag","online":"true"}
                ]}}
                """)
        ])
        let interfaces = try await client.readNetworkInterfaces(for: profile)
        XCTAssertEqual(interfaces.rows.map(\.name), ["eth2", "eth10", "loop"])
        XCTAssertEqual(interfaces.rows.map(\.status), [.up, .unknown, .unknown])
        XCTAssertTrue(interfaces.isPartial)
        let services = try await client.readReportedServices(for: profile)
        XCTAssertEqual(services.rows.map(\.name), ["Bad Flag", "Dynamic Remote Access", "Dynamic Remote Access", "Unraid API", "Zed Service"])
        XCTAssertEqual(services.rows.map(\.status), [.unknown, .enabled, .disabled, .online, .offline])
        XCTAssertTrue(services.isPartial)

        let requests = FixtureProtocol.requests
        XCTAssertEqual(requests.count, 2)
        XCTAssertTrue(requests.allSatisfy {
            $0.httpMethod == "POST" && $0.url == profile.graphQLEndpoint
                && $0.value(forHTTPHeaderField: "x-api-key") == profile.apiKey
        })
        struct Operation: Decodable { let query: String }
        let queries = try requests.map { try JSONDecoder().decode(Operation.self, from: XCTUnwrap($0.httpBody)).query }
        XCTAssertEqual(queries, [
            "query FunraidNetworkInterfaces { networkInterfaces { id name operstate } }",
            "query FunraidServices { services { id name online } }"
        ])
    }

    func testPermissionAndTransportByGroup() async {
        let client = client(with: [
            .init(403, ""),
            .init(400, #"{"errors":[{"extensions":{"code":"UNAUTHORIZED"}}]}"#),
            .init(200, #"{"errors":[{"path":["services",0,"online"],"extensions":{"code":"FORBIDDEN"}}]}"#),
            .init(401, ""),
            .init(200, #"{"errors":[{"path":["networkInterfaces"],"extensions":{"code":"UNAUTHENTICATED"}}]}"#),
            .init(302, ""),
            .init(500, ""),
            .init(200, "invalid")
        ])
        await expectError(NetworkServicesReadError.permissionRequired(.interfaces)) {
            try await client.readNetworkInterfaces(for: self.profile)
        }
        for _ in 0..<2 {
            await expectError(NetworkServicesReadError.permissionRequired(.services)) {
                try await client.readReportedServices(for: self.profile)
            }
        }
        for _ in 0..<2 {
            await expectError(UnraidError.rejectedKey) { try await client.readNetworkInterfaces(for: self.profile) }
        }
        await expectError(UnraidError.redirected) { try await client.readReportedServices(for: self.profile) }
        for _ in 0..<2 {
            await expectError(NetworkServicesReadError.unavailable(.services)) {
                try await client.readReportedServices(for: self.profile)
            }
        }
    }

    func testCleanEmptyDiffersFromMissingAndFailedLists() async throws {
        let client = client(with: [
            .init(200, #"{"data":{"services":[]}}"#),
            .init(200, #"{"data":{"services":null}}"#),
            .init(200, #"{"data":{"services":[{"name":"no id"}]}}"#),
            .init(200, #"{"data":{"services":[]},"errors":[{"path":["services"]}]}"#)
        ])
        let reading = try await client.readReportedServices(for: profile)
        XCTAssertTrue(reading.rows.isEmpty)
        XCTAssertFalse(reading.isPartial)
        for _ in 0..<3 {
            await expectError(NetworkServicesReadError.unavailable(.services)) {
                try await client.readReportedServices(for: self.profile)
            }
        }
    }

    func testEachSectionRetriesIndependentlyAndRetainsItsOwnSnapshot() async {
        let snapshot = NetworkServicesReading(rows: [], isPartial: false, fetchedAt: .distantPast)
        let fixture = SectionReader(snapshot)
        let state = FunraidState(
            networkInterfacesReader: { _ in await fixture.readInterfaces() },
            reportedServicesReader: { _ in try await fixture.readServices() }
        )
        state.setProfile(profile, reading: nil)
        await state.refreshNetworkAndServices()
        XCTAssertEqual(state.networkInterfaces.reading, snapshot)
        XCTAssertEqual(state.reportedServices.reading, snapshot)
        await state.reportedServices.refresh(for: state.profile)
        XCTAssertEqual(state.reportedServices.error as? NetworkServicesReadError, .permissionRequired(.services))
        XCTAssertEqual(state.reportedServices.reading, snapshot)
        XCTAssertEqual(state.networkInterfaces.reading, snapshot)
        XCTAssertNil(state.networkInterfaces.error)
        let counts = await fixture.counts
        XCTAssertEqual(counts.interfaceReads, 1)
        XCTAssertEqual(counts.serviceReads, 2)
        state.setProfile(nil, reading: nil)
        XCTAssertNil(state.networkInterfaces.reading)
        XCTAssertNil(state.reportedServices.reading)
        XCTAssertNil(state.reportedServices.error)
    }

    func testProfileChangeClearsBothAndDiscardsLateReply() async throws {
        let old = NetworkServicesReading(rows: [], isPartial: false, fetchedAt: .distantPast)
        let new = NetworkServicesReading(rows: [], isPartial: false, fetchedAt: .now)
        let replacement = try ServerProfile(address: profile.origin.absoluteString, apiKey: "replacement-key")
        let held = HeldRefresh(original: old, replacement: new, replacementKey: replacement.apiKey)
        let state = FunraidState(
            networkInterfacesReader: { try await held.read($0) },
            reportedServicesReader: { candidate in candidate.apiKey == replacement.apiKey ? new : old }
        )
        state.setProfile(profile, reading: nil)
        await state.refreshNetworkAndServices()
        await state.refreshNetworkAndServices()
        let late = Task { await state.refreshNetworkAndServices() }
        await held.waitForHeldRefresh()
        state.setProfile(replacement, reading: nil)
        XCTAssertNil(state.networkInterfaces.reading)
        XCTAssertNil(state.reportedServices.reading)
        await state.refreshNetworkAndServices()
        await held.release()
        await late.value
        XCTAssertEqual(state.networkInterfaces.reading, new)
        XCTAssertEqual(state.reportedServices.reading, new)
    }

    private func client(with replies: [FixtureProtocol.Reply]) -> UnraidClient {
        FixtureProtocol.reset(replies)
        return UnraidClient(configuration: FixtureProtocol.configuration())
    }

    private func expectError<Failure: Error & Equatable>(
        _ expected: Failure, file: StaticString = #filePath, line: UInt = #line,
        action: () async throws -> NetworkServicesReading
    ) async {
        do {
            _ = try await action()
            XCTFail("Expected \(expected)", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? Failure, expected, file: file, line: line)
        }
    }
}

private actor SectionReader {
    let snapshot: NetworkServicesReading
    private(set) var counts = (interfaceReads: 0, serviceReads: 0)

    init(_ snapshot: NetworkServicesReading) {
        self.snapshot = snapshot
    }

    func readInterfaces() -> NetworkServicesReading {
        counts.interfaceReads += 1
        return snapshot
    }

    func readServices() throws -> NetworkServicesReading {
        counts.serviceReads += 1
        guard counts.serviceReads == 1 else { throw NetworkServicesReadError.permissionRequired(.services) }
        return snapshot
    }
}
