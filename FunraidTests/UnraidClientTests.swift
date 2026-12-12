import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import Funraid

final class UnraidClientTests: XCTestCase {
    func testRequestUsesTrustedOriginAndDashboardOperation() throws {
        let profile = try ServerProfile(address: " https://TOWER.example:443/ ", apiKey: "example-key")
        let request = try UnraidClient.request(for: profile)

        XCTAssertEqual(request.url?.absoluteString, "https://tower.example/graphql")
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.value(forHTTPHeaderField: "x-api-key"), "example-key")
        let body = try XCTUnwrap(request.httpBody)
        let packet = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: String])
        XCTAssertEqual(Set(packet.keys), ["query"])
        let query = try XCTUnwrap(packet["query"])
        XCTAssertTrue(query.contains("query FunraidDashboard"))
        XCTAssertTrue(query.contains("vars { name version mdColor mdNumMissing mdNumDisabled mdResyncAction mdResyncPos mdResyncDt }"))
        XCTAssertTrue(query.contains("parityCheckStatus { status }"))
        XCTAssertFalse(query.contains("example-key"))
    }

    func testRejectsInvalidOriginsAndKeys() throws {
        for address in [
            "tower.example", "http://tower.example", "https://user@tower.example",
            "https://tower.example/Main", "https://tower.example?key=x", "https://tower.example:65536"
        ] {
            XCTAssertThrowsError(try ServerProfile(address: address, apiKey: "example-key"), address) {
                XCTAssertEqual($0 as? UnraidError, .invalidAddress)
            }
        }
        XCTAssertEqual(
            try ServerProfile.normalizedOrigin("https://tower.example:8443").absoluteString,
            "https://tower.example:8443"
        )
        XCTAssertThrowsError(try ServerProfile(address: "https://tower.example", apiKey: "bad\nkey")) {
            XCTAssertEqual($0 as? UnraidError, .invalidKey)
        }
    }

    func testReadsIdentityFromDashboardResponse() throws {
        let timestamp = Date(timeIntervalSince1970: 1)
        let response = """
            {"data":{"vars":{"name":"Test Tower","version":"7.4.1","mdNumDisabled":1},
                     "array":{"state":"STARTED","parityCheckStatus":{"status":"COMPLETED"}}}}
            """
        let reading = try UnraidClient.reading(from: Data(response.utf8), statusCode: 200, fetchedAt: timestamp)

        XCTAssertEqual(reading.name, "Test Tower")
        XCTAssertEqual(reading.version, "7.4.1")
        XCTAssertEqual(reading.fetchedAt, timestamp)
    }

    func testPartialErrorsOnlyHideAffectedIdentityFields() throws {
        let response = """
            {"data":{"vars":{"name":"Test Tower","version":"7.4.0"}},
             "errors":[{"path":["vars","name"]},{"path":["array","disks",0,"status"]}]}
            """
        let reading = try UnraidClient.reading(from: Data(response.utf8), statusCode: 200)

        XCTAssertNil(reading.name)
        XCTAssertEqual(reading.version, "7.4.0")
    }

    func testReportsRejectedKeyAndRedirect() {
        let rejected = """
            {"data":null,"errors":[{"path":["vars"],"extensions":{"code":"UNAUTHENTICATED"}}]}
            """
        XCTAssertThrowsError(try UnraidClient.reading(from: Data(rejected.utf8), statusCode: 200)) {
            XCTAssertEqual($0 as? UnraidError, .rejectedKey)
        }
        XCTAssertThrowsError(try UnraidClient.reading(from: Data(), statusCode: 307)) {
            XCTAssertEqual($0 as? UnraidError, .redirected)
        }
    }

    func testRejectsEarlierAndUnrecognizedVersions() {
        for version in ["7.3.1", "7.4.0-rc.1", "-"] {
            let response = """
                {"data":{"vars":{"name":"Test Tower","version":"\(version)"}}}
                """
            XCTAssertThrowsError(try UnraidClient.reading(from: Data(response.utf8), statusCode: 200)) {
                let expected: UnraidError = version == "-" ? .unknownVersion : .unsupportedVersion(version)
                XCTAssertEqual($0 as? UnraidError, expected)
            }
        }
    }
}
