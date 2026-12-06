import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

enum UnraidError: LocalizedError, Equatable {
    case invalidAddress, invalidKey, rejectedKey, insufficientPermissions
    case unreachable, timedOut, untrustedCertificate, redirected
    case unexpectedResponse, unknownVersion, unsupportedVersion(String)

    var errorDescription: String? {
        switch self {
        case .invalidAddress:
            "Enter the server’s HTTPS address, including its port if needed."
        case .invalidKey:
            "Enter the complete Unraid API key."
        case .rejectedKey:
            "Unraid rejected the API key. Check the key in connection settings."
        case .insufficientPermissions:
            "The key needs permission to read the Unraid server variables and array."
        case .unreachable:
            "The server is unreachable. Check the address and your LAN or Tailscale connection."
        case .timedOut:
            "The server took too long to respond. Try again."
        case .untrustedCertificate:
            "The server’s certificate could not be verified. Use its trusted HTTPS address."
        case .redirected:
            "The server redirected the API request. Enter the final HTTPS address."
        case .unexpectedResponse:
            "Funraid couldn’t read a dashboard response from this Unraid address."
        case .unknownVersion:
            "Funraid couldn’t verify the Unraid version."
        case let .unsupportedVersion(version):
            "This server reports Unraid \(version). Funraid requires Unraid 7.4.0 or later."
        }
    }
}

struct UnraidClient: Sendable {
    private let session: URLSession

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 15
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        session = URLSession(configuration: configuration, delegate: RejectRedirects(), delegateQueue: nil)
    }

    func dashboard(for profile: ServerProfile) async throws -> DashboardReading {
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: Self.request(for: profile))
        } catch let error as URLError {
            switch error.code {
            case .cancelled: throw CancellationError()
            case .timedOut: throw UnraidError.timedOut
            case .secureConnectionFailed, .serverCertificateHasBadDate, .serverCertificateUntrusted,
                 .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid:
                throw UnraidError.untrustedCertificate
            default: throw UnraidError.unreachable
            }
        }
        guard let response = response as? HTTPURLResponse else { throw UnraidError.unexpectedResponse }
        return try Self.reading(from: data, statusCode: response.statusCode)
    }

    static func request(for profile: ServerProfile) throws -> URLRequest {
        var request = URLRequest(url: profile.graphQLEndpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(profile.apiKey, forHTTPHeaderField: "x-api-key")
        request.httpBody = try JSONEncoder().encode(Operation(query: dashboardQuery))
        return request
    }

    static func reading(from data: Data, statusCode: Int, fetchedAt: Date = .now) throws -> DashboardReading {
        switch statusCode {
        case 200: break
        case 300..<400: throw UnraidError.redirected
        case 401: throw UnraidError.rejectedKey
        case 403: throw UnraidError.insufficientPermissions
        default: throw UnraidError.unexpectedResponse
        }

        guard let result = try? JSONDecoder().decode(Response.self, from: data) else {
            throw UnraidError.unexpectedResponse
        }
        let failures = result.errors ?? []
        if failures.contains(where: { $0.code == "UNAUTHENTICATED" }) {
            throw UnraidError.rejectedKey
        }

        let variables = result.data?.vars
        let storage = result.data?.array
        let name = nonEmpty(result.available(variables?.name, at: ["vars", "name"]))
        let version = nonEmpty(result.available(variables?.version, at: ["vars", "version"]))
        let array = ArrayReading(
            state: result.available(storage?.state, at: ["array", "state"]),
            missingCount: result.available(variables?.mdNumMissing, at: ["vars", "mdNumMissing"]),
            disabledCount: result.available(variables?.mdNumDisabled, at: ["vars", "mdNumDisabled"]),
            dataDrives: result.drives(storage?.disks, field: "disks", slot: DiskSlot.data),
            parityDrives: result.drives(storage?.parities, field: "parities", slot: DiskSlot.parity)
        )
        let parityCheck = ParityCheckStatus(
            apiStatus: result.available(storage?.parityCheckStatus?.status, at: ["array", "parityCheckStatus", "status"]),
            resyncAction: result.available(variables?.mdResyncAction, at: ["vars", "mdResyncAction"]),
            resyncPosition: result.available(variables?.mdResyncPos, at: ["vars", "mdResyncPos"]),
            resyncDeltaTime: result.available(variables?.mdResyncDt, at: ["vars", "mdResyncDt"])
        )

        if name == nil, version == nil, array.status == .unavailable, parityCheck == .unavailable {
            if failures.contains(where: { $0.code == "FORBIDDEN" || $0.code == "UNAUTHORIZED" }) {
                throw UnraidError.insufficientPermissions
            }
            throw UnraidError.unexpectedResponse
        }
        if let version { try checkVersion(version) }
        return DashboardReading(name: name, version: version, array: array, parityCheck: parityCheck, fetchedAt: fetchedAt)
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
            return nil
        }
        return value
    }

    private static func checkVersion(_ version: String) throws {
        let release = version.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        let components = release[0].split(separator: ".", omittingEmptySubsequences: false)
        let numbers = components.compactMap { Int($0) }
        guard components.count == 3, numbers.count == 3, numbers.allSatisfy({ $0 >= 0 }) else {
            throw UnraidError.unknownVersion
        }
        let minimum = [7, 4, 0]
        if numbers.lexicographicallyPrecedes(minimum) || (numbers == minimum && release.count > 1) {
            throw UnraidError.unsupportedVersion(version)
        }
    }

    private static let dashboardQuery = """
        query FunraidDashboard {
          vars { name version mdNumMissing mdNumDisabled mdResyncAction mdResyncPos mdResyncDt }
          array {
            state
            disks { idx status }
            parities { idx status }
            parityCheckStatus { status }
          }
        }
        """

    private struct Operation: Encodable {
        let query: String
    }

    private struct Response: Decodable {
        let data: Values?
        let errors: [Failure]?

        func available<Value>(_ value: Value?, at path: [PathComponent]) -> Value? {
            if errors?.contains(where: { $0.affects(path) }) == true { return nil }
            return value
        }

        func drives(_ disks: [Disk?]?, field: String, slot: (Int) -> DiskSlot) -> [AttachedDrive]? {
            let listPath: [PathComponent] = ["array", .field(field)]
            return available(disks, at: listPath)?.enumerated().map { offset, disk in
                let path = listPath + [.index(offset)]
                let index = available(disk?.idx, at: path + ["idx"]).flatMap { $0 >= 0 ? $0 : nil }
                return AttachedDrive(slot: index.map(slot), status: available(disk?.status, at: path + ["status"]))
            }
        }

        struct Values: Decodable {
            let vars: Variables?
            let array: Storage?
        }

        struct Variables: Decodable {
            let name: String?
            let version: String?
            let mdNumMissing: Int?
            let mdNumDisabled: Int?
            let mdResyncAction: String?
            let mdResyncPos: String?
            let mdResyncDt: String?
        }

        struct Storage: Decodable {
            let state: String?
            let disks: [Disk?]?
            let parities: [Disk?]?
            let parityCheckStatus: ParityCheck?

            struct ParityCheck: Decodable {
                let status: String?
            }
        }

        struct Disk: Decodable {
            let idx: Int?
            let status: String?
        }

        struct Failure: Decodable {
            let path: [PathComponent]?
            let extensions: Extensions?

            var code: String? { extensions?.code }

            func affects(_ location: [PathComponent]) -> Bool {
                location.starts(with: path ?? [])
            }

            struct Extensions: Decodable {
                let code: String?
            }
        }

        enum PathComponent: Decodable, Equatable, ExpressibleByStringLiteral {
            case field(String), index(Int)

            init(stringLiteral value: String) {
                self = .field(value)
            }

            init(from decoder: any Decoder) throws {
                let value = try decoder.singleValueContainer()
                if let field = try? value.decode(String.self) {
                    self = .field(field)
                } else {
                    self = .index(try value.decode(Int.self))
                }
            }
        }
    }

    private final class RejectRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _ session: URLSession,
            task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest,
            completionHandler: @escaping @Sendable (URLRequest?) -> Void
        ) {
            completionHandler(nil)
        }
    }
}
