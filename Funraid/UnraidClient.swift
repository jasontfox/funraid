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

    init(configuration: URLSessionConfiguration = .ephemeral) {
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 15
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        session = URLSession(configuration: configuration, delegate: RejectRedirects(), delegateQueue: nil)
    }

    func dashboard(for profile: ServerProfile) async throws -> DashboardReading {
        let (data, status) = try await execute(Self.request(for: profile))
        return try Self.reading(from: data, statusCode: status)
    }

    func serverOverview(for profile: ServerProfile) async throws -> ServerOverviewReading {
        let query = """
            query FunraidServerOverview {
              info { time os { uptime } }
              metrics { cpu { percentTotal } memory { total percentTotal } }
            }
            """
        let (data, status) = try await execute(Self.request(for: profile, query: query))
        switch status {
        case 200, 400: break
        case 300..<400: throw UnraidError.redirected
        case 401: throw UnraidError.rejectedKey
        case 403: throw ServerOverviewError.permissionRequired
        default: throw ServerOverviewError.unavailable
        }
        guard let response = try? JSONDecoder().decode(ServerOverviewResponse.self, from: data) else {
            throw ServerOverviewError.unavailable
        }
        return try response.reading(acceptData: status == 200)
    }

    func shares(for profile: ServerProfile) async throws -> SharesReading {
        let query = "query FunraidShares { shares { name free } }"
        let (data, status) = try await execute(Self.request(for: profile, query: query))
        switch status {
        case 200, 400: break
        case 300..<400: throw UnraidError.redirected
        case 401: throw UnraidError.rejectedKey
        case 403: throw SharesReadError.permissionRequired
        default: throw SharesReadError.unavailable
        }
        guard let response = try? JSONDecoder().decode(SharesResponse.self, from: data) else {
            throw SharesReadError.unavailable
        }
        return try response.reading(acceptData: status == 200)
    }

    func installedPlugins(for profile: ServerProfile) async throws -> PluginsReading {
        let query = "query FunraidInstalledPlugins { installedUnraidPlugins }"
        let (data, status) = try await execute(Self.request(for: profile, query: query))
        switch status {
        case 200, 400: break
        case 300..<400: throw UnraidError.redirected
        case 401: throw UnraidError.rejectedKey
        case 403: throw PluginsReadError.permissionRequired
        default: throw PluginsReadError.unavailable
        }
        guard let response = try? JSONDecoder().decode(PluginsResponse.self, from: data) else {
            throw PluginsReadError.unavailable
        }
        return try response.reading(acceptData: status == 200)
    }

    func virtualMachines(for profile: ServerProfile) async throws -> VirtualMachinesReading {
        let query = "query FunraidVirtualMachines { vms { domains { id name state } } }"
        let (data, status) = try await execute(Self.request(for: profile, query: query))
        switch status {
        case 200, 400: break
        case 300..<400: throw UnraidError.redirected
        case 401: throw UnraidError.rejectedKey
        case 403: throw VirtualMachinesReadError.permissionRequired
        default: throw VirtualMachinesReadError.unavailable
        }
        guard let response = try? JSONDecoder().decode(VirtualMachinesResponse.self, from: data) else {
            throw VirtualMachinesReadError.unavailable
        }
        return try response.reading(acceptData: status == 200)
    }

    func dockerContainers(for profile: ServerProfile) async throws -> DockerReading {
        var result = try await dockerResponse(for: profile, omitting: [])
        if let rejectedFields = Self.rejectedDockerFields(in: result.response.errors) {
            try Task.checkCancellation()
            result = try await dockerResponse(for: profile, omitting: rejectedFields)
        }
        guard result.status == 200 else { throw DockerReadError.unavailable }
        return try result.response.dockerReading(for: profile.origin)
    }

    private func dockerResponse(
        for profile: ServerProfile, omitting fields: Set<DockerOptionalField>
    ) async throws -> (response: Response, status: Int) {
        let selection = DockerOptionalField.allCases.filter { !fields.contains($0) }.map(\.rawValue)
        let query = "query FunraidDockerContainers { docker { containers { id names state autoStart \(selection.joined(separator: " ")) } } }"
        let (data, status) = try await execute(Self.request(for: profile, query: query))
        switch status {
        case 200, 400: break
        case 300..<400: throw UnraidError.redirected
        case 401: throw UnraidError.rejectedKey
        case 403: throw DockerReadError.permissionRequired
        default: throw DockerReadError.unavailable
        }

        guard let response = try? JSONDecoder().decode(Response.self, from: data) else {
            throw DockerReadError.unavailable
        }
        if response.errors?.contains(where: { $0.code == "UNAUTHENTICATED" }) == true {
            throw UnraidError.rejectedKey
        }
        if response.errors?.contains(where: \.deniesDockerList) == true {
            throw DockerReadError.permissionRequired
        }
        return (response, status)
    }

    private func execute(_ request: URLRequest) async throws -> (Data, Int) {
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: request)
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
        return (data, response.statusCode)
    }

    static func request(for profile: ServerProfile) throws -> URLRequest {
        try request(for: profile, query: dashboardQuery)
    }

    private static func request(for profile: ServerProfile, query: String) throws -> URLRequest {
        var request = URLRequest(url: profile.graphQLEndpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(profile.apiKey, forHTTPHeaderField: "x-api-key")
        request.httpBody = try JSONEncoder().encode(Operation(query: query))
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
            arrayColor: result.available(variables?.mdColor, at: ["vars", "mdColor"]),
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

    private enum DockerOptionalField: String, CaseIterable {
        case iconUrl
        case isUpdateAvailable
    }

    private static func rejectedDockerFields(in errors: [Response.Failure]?) -> Set<DockerOptionalField>? {
        guard let errors, !errors.isEmpty else { return nil }
        var rejected: Set<DockerOptionalField> = []
        for error in errors {
            guard error.code == "GRAPHQL_VALIDATION_FAILED",
                  let field = DockerOptionalField.allCases.first(where: {
                      error.message?.hasPrefix("Cannot query field \"\($0.rawValue)\" on type \"DockerContainer\".") == true
                  }) else { return nil }
            rejected.insert(field)
        }
        return rejected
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
          vars { name version mdColor mdNumMissing mdNumDisabled mdResyncAction mdResyncPos mdResyncDt }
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

    // Decode one value or record without discarding its siblings if its type is unexpected.
    private struct Tolerant<Value: Decodable>: Decodable {
        let value: Value?

        init(from decoder: any Decoder) throws {
            let container = try decoder.singleValueContainer()
            value = try? container.decode(Value.self)
        }
    }

    private struct VirtualMachinesResponse: Decodable {
        let data: Values?
        let errors: [Response.Failure]?

        func reading(acceptData: Bool) throws -> VirtualMachinesReading {
            if errors?.contains(where: { $0.code == "UNAUTHENTICATED" }) == true {
                throw UnraidError.rejectedKey
            }
            if errors?.contains(where: { failure in
                guard failure.code == "FORBIDDEN" || failure.code == "UNAUTHORIZED" else { return false }
                switch failure.path?.first {
                case nil, .field("vms"): return true
                default: return false
                }
            }) == true {
                throw VirtualMachinesReadError.permissionRequired
            }
            let listPath: [Response.PathComponent] = ["vms", "domains"]
            guard acceptData, let items = available(data?.vms?.domains, at: listPath) else {
                throw VirtualMachinesReadError.unavailable
            }
            var isPartial = errors?.contains { $0.path?.starts(with: listPath) == true } ?? false
            if items.isEmpty, isPartial { throw VirtualMachinesReadError.unavailable }

            var ids: Set<String> = []
            let rows = items.enumerated().compactMap { index, item -> VirtualMachine? in
                let path = listPath + [.index(index)]
                guard let item = item.value, let id = available(item.id?.value, at: path + ["id"]),
                      UnraidClient.nonEmpty(id) != nil, ids.insert(id).inserted else {
                    isPartial = true
                    return nil
                }
                let name = UnraidClient.nonEmpty(available(item.name?.value, at: path + ["name"]))
                let apiState = available(item.state?.value, at: path + ["state"])
                let state = VirtualMachine.PowerState(apiValue: apiState)
                if name == nil || (state == .unknown && apiState != "NOSTATE") { isPartial = true }
                return VirtualMachine(id: id, name: name ?? "Unnamed VM", state: state)
            }.sorted {
                let order = $0.name.localizedStandardCompare($1.name)
                return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
            }
            guard items.isEmpty || !rows.isEmpty else { throw VirtualMachinesReadError.unavailable }
            return VirtualMachinesReading(rows: rows, isPartial: isPartial, fetchedAt: .now)
        }

        private func available<Value>(_ value: Value?, at path: [Response.PathComponent]) -> Value? {
            Response.Failure.available(value, at: path, errors: errors)
        }

        struct Values: Decodable {
            let vms: Group?
        }

        struct Group: Decodable {
            let domains: [Tolerant<Row>]?
        }

        struct Row: Decodable {
            let id: Tolerant<String>?
            let name: Tolerant<String>?
            let state: Tolerant<String>?
        }
    }

    private struct PluginsResponse: Decodable {
        let data: Values?
        let errors: [Response.Failure]?

        func reading(acceptData: Bool) throws -> PluginsReading {
            if errors?.contains(where: { $0.code == "UNAUTHENTICATED" }) == true {
                throw UnraidError.rejectedKey
            }
            let listPath: [Response.PathComponent] = ["installedUnraidPlugins"]
            let failures = (errors ?? []).filter { $0.affects(listPath) || $0.path?.starts(with: listPath) == true }
            if failures.contains(where: { $0.code == "FORBIDDEN" || $0.code == "UNAUTHORIZED" }) {
                throw PluginsReadError.permissionRequired
            }
            guard acceptData, failures.isEmpty, let filenames = data?.installedUnraidPlugins else {
                throw PluginsReadError.unavailable
            }

            var ids: Set<String> = []
            var isPartial = false
            let rows = filenames.compactMap { filename -> PluginManifest? in
                guard let filename = filename.value, let plugin = PluginManifest(filename: filename) else {
                    isPartial = true
                    return nil
                }
                return ids.insert(plugin.id).inserted ? plugin : nil
            }.sorted {
                let order = $0.name.localizedStandardCompare($1.name)
                return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
            }
            guard filenames.isEmpty || !rows.isEmpty else { throw PluginsReadError.unavailable }
            return PluginsReading(rows: rows, isPartial: isPartial, fetchedAt: .now)
        }

        struct Values: Decodable {
            let installedUnraidPlugins: [Tolerant<String>]?
        }
    }

    private struct SharesResponse: Decodable {
        let data: Values?
        let errors: [Response.Failure]?

        func reading(acceptData: Bool) throws -> SharesReading {
            let listPath: [Response.PathComponent] = ["shares"]
            if errors?.contains(where: { $0.code == "UNAUTHENTICATED" }) == true {
                throw UnraidError.rejectedKey
            }
            let denials = (errors ?? []).filter {
                ($0.code == "FORBIDDEN" || $0.code == "UNAUTHORIZED")
                    && ($0.affects(listPath) || $0.path?.starts(with: listPath) == true)
            }
            let needsPermission = !denials.isEmpty
            guard acceptData,
                  let items = Response.Failure.available(data?.shares, at: listPath, errors: errors) else {
                throw needsPermission ? SharesReadError.permissionRequired : .unavailable
            }
            if items.isEmpty {
                guard errors?.contains(where: { $0.path?.starts(with: listPath) == true }) != true else {
                    throw needsPermission ? SharesReadError.permissionRequired : .unavailable
                }
                return SharesReading(rows: [], isPartial: false, needsPermission: false, fetchedAt: .now)
            }

            var occurrences: [String: Int] = [:]
            var isPartial = errors?.contains { $0.path?.starts(with: listPath) == true } ?? false
            let rows = items.enumerated().compactMap { index, item -> ShareRow? in
                let path = listPath + [.index(index)]
                guard let item = item.value,
                      let name = Response.Failure.available(item.name?.value, at: path + ["name"], errors: errors),
                      UnraidClient.nonEmpty(name) != nil else {
                    isPartial = true
                    return nil
                }
                let free = bytes(item.free?.value, at: path + ["free"])
                if free == nil { isPartial = true }
                let occurrence = occurrences[name, default: 0]
                occurrences[name] = occurrence + 1
                return ShareRow(id: .init(name: name, occurrence: occurrence), name: name, freeBytes: free)
            }
            guard !rows.isEmpty else {
                throw needsPermission ? SharesReadError.permissionRequired : .unavailable
            }
            // Swift's stable sort keeps server order for names that compare equally.
            let sorted = rows.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            return SharesReading(rows: sorted, isPartial: isPartial, needsPermission: needsPermission, fetchedAt: .now)
        }

        private func bytes(_ kilobytes: Int64?, at path: [Response.PathComponent]) -> Int64? {
            guard let kilobytes = Response.Failure.available(kilobytes, at: path, errors: errors),
                  kilobytes > 0 else { return nil }
            let (value, overflow) = kilobytes.multipliedReportingOverflow(by: 1_000)
            return overflow ? nil : value
        }

        struct Values: Decodable {
            let shares: [Tolerant<Row>]?
        }

        struct Row: Decodable {
            let name: Tolerant<String>?
            let free: Tolerant<Int64>?
        }
    }

    private struct ServerOverviewResponse: Decodable {
        let data: Values?
        let errors: [Response.Failure]?

        func reading(acceptData: Bool) throws -> ServerOverviewReading {
            if errors?.contains(where: { $0.code == "UNAUTHENTICATED" }) == true {
                throw UnraidError.rejectedKey
            }
            let needsPermission = errors?.contains { failure in
                guard failure.code == "FORBIDDEN" || failure.code == "UNAUTHORIZED" else { return false }
                switch failure.path?.first {
                case nil, .field("info"), .field("metrics"): return true
                default: return false
                }
            } ?? false

            let now = available(data?.info?.time, at: ["info", "time"]).flatMap(Self.timestamp)
            let boot = available(data?.info?.os?.uptime, at: ["info", "os", "uptime"]).flatMap(Self.timestamp)
            let uptime = now.flatMap { now in boot.map { now.timeIntervalSince($0) } }.flatMap { $0 >= 0 ? $0 : nil }
            let cpu = Self.percent(available(data?.metrics?.cpu?.percentTotal, at: ["metrics", "cpu", "percentTotal"]))
            let total = available(data?.metrics?.memory?.total, at: ["metrics", "memory", "total"])
            let memory = (total ?? 0) > 0
                ? Self.percent(available(data?.metrics?.memory?.percentTotal, at: ["metrics", "memory", "percentTotal"]))
                : nil

            guard acceptData, uptime != nil || cpu != nil || memory != nil else {
                throw needsPermission ? ServerOverviewError.permissionRequired : .unavailable
            }
            return ServerOverviewReading(
                uptimeSeconds: uptime, cpuPercent: cpu, memoryPercent: memory,
                needsPermission: needsPermission, fetchedAt: .now
            )
        }

        private func available<Value>(_ scalar: Tolerant<Value>?, at path: [Response.PathComponent]) -> Value? {
            Response.Failure.available(scalar?.value, at: path, errors: errors)
        }

        private static func timestamp(_ string: String) -> Date? {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = formatter.date(from: string) { return date }
            formatter.formatOptions = [.withInternetDateTime]
            return formatter.date(from: string)
        }

        private static func percent(_ value: Double?) -> Double? {
            value.flatMap { (0...100).contains($0) ? $0 : nil }
        }

        struct Values: Decodable {
            let info: Info?
            let metrics: Metrics?
        }

        struct Info: Decodable {
            let time: Tolerant<String>?
            let os: OS?

            struct OS: Decodable {
                let uptime: Tolerant<String>?
            }
        }

        struct Metrics: Decodable {
            let cpu: CPU?
            let memory: Memory?

            struct CPU: Decodable {
                let percentTotal: Tolerant<Double>?
            }

            struct Memory: Decodable {
                let total: Tolerant<Int64>?
                let percentTotal: Tolerant<Double>?
            }
        }
    }

    private struct Response: Decodable {
        let data: Values?
        let errors: [Failure]?

        func available<Value>(_ value: Value?, at path: [PathComponent]) -> Value? {
            Failure.available(value, at: path, errors: errors)
        }

        func drives(_ disks: [Disk?]?, field: String, slot: (Int) -> DiskSlot) -> [AttachedDrive]? {
            let listPath: [PathComponent] = ["array", .field(field)]
            return available(disks, at: listPath)?.enumerated().map { offset, disk in
                let path = listPath + [.index(offset)]
                let index = available(disk?.idx, at: path + ["idx"]).flatMap { $0 >= 0 ? $0 : nil }
                return AttachedDrive(slot: index.map(slot), status: available(disk?.status, at: path + ["status"]))
            }
        }

        func dockerReading(for serverOrigin: URL) throws -> DockerReading {
            let listPath: [PathComponent] = ["docker", "containers"]
            guard let rows = available(data?.docker?.containers, at: listPath) else {
                throw DockerReadError.unavailable
            }
            if rows.isEmpty {
                return DockerReading(containers: [], isPartial: false, fetchedAt: .now)
            }
            var ids: Set<String> = []
            var isPartial = errors?.contains(where: { $0.path?.starts(with: listPath) == true }) == true
            let containers = rows.enumerated().compactMap { offset, row -> DockerContainer? in
                let path = listPath + [.index(offset)]
                guard let row, let id = UnraidClient.nonEmpty(available(row.id, at: path + ["id"])),
                      ids.insert(id).inserted else {
                    isPartial = true
                    return nil
                }
                let names = available(row.names, at: path + ["names"]) ?? []
                let name = names.lazy.compactMap { candidate -> String? in
                    guard let candidate = UnraidClient.nonEmpty(candidate) else { return nil }
                    return UnraidClient.nonEmpty(candidate.hasPrefix("/") ? String(candidate.dropFirst()) : candidate)
                }.first ?? "Unnamed container"
                let iconURL = available(row.iconUrl, at: path + ["iconUrl"]).flatMap {
                    URL(string: $0, encodingInvalidCharacters: false)
                }
                return DockerContainer(
                    id: id,
                    name: name,
                    state: .init(apiValue: available(row.state, at: path + ["state"])),
                    update: .init(available: available(row.isUpdateAvailable, at: path + ["isUpdateAvailable"])),
                    autostart: .init(enabled: available(row.autoStart, at: path + ["autoStart"])),
                    iconURL: iconURL.flatMap { DockerContainer.permitsIconURL($0, serverOrigin: serverOrigin) ? $0 : nil }
                )
            }.sorted {
                let order = $0.name.localizedStandardCompare($1.name)
                return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
            }
            guard !containers.isEmpty else { throw DockerReadError.unavailable }
            return DockerReading(containers: containers, isPartial: isPartial, fetchedAt: .now)
        }

        struct Values: Decodable {
            let vars: Variables?
            let array: Storage?
            let docker: Docker?
        }

        struct Docker: Decodable {
            let containers: [Container?]?

            struct Container: Decodable {
                let id: String?
                let names: [String?]?
                let state: String?
                let autoStart: Bool?
                let iconUrl: String?
                let isUpdateAvailable: Bool?
            }
        }

        struct Variables: Decodable {
            let name: String?
            let version: String?
            let mdColor: String?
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
            let message: String?

            var code: String? { extensions?.code }

            var deniesDockerList: Bool {
                (code == "FORBIDDEN" || code == "UNAUTHORIZED")
                    && (path == ["docker"] || path == ["docker", "containers"])
            }

            func affects(_ location: [PathComponent]) -> Bool {
                location.starts(with: path ?? [])
            }

            static func available<Value>(_ value: Value?, at path: [PathComponent], errors: [Failure]?) -> Value? {
                if errors?.contains(where: { $0.affects(path) }) == true { return nil }
                return value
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
