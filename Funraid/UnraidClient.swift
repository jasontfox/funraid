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
    private let dockerUpdateSession: URLSession
    private let arrayStateSession: URLSession
    private let parityActionSession: URLSession

    enum DockerTimeout: TimeInterval {
        case standard = 15
        case update = 300
    }

    init(configuration: URLSessionConfiguration = .ephemeral) {
        configuration.timeoutIntervalForRequest = DockerTimeout.standard.rawValue
        configuration.timeoutIntervalForResource = DockerTimeout.standard.rawValue
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        let session = URLSession(configuration: configuration, delegate: RejectRedirects(), delegateQueue: nil)
        self.session = session

        // URLSession copies its configuration when it is created.
        let updateConfiguration = session.configuration
        updateConfiguration.timeoutIntervalForRequest = DockerTimeout.update.rawValue
        updateConfiguration.timeoutIntervalForResource = DockerTimeout.update.rawValue
        dockerUpdateSession = URLSession(configuration: updateConfiguration, delegate: RejectRedirects(), delegateQueue: nil)

        func actionSession(seconds: TimeInterval) -> URLSession {
            let actionConfiguration = session.configuration
            actionConfiguration.timeoutIntervalForRequest = seconds
            actionConfiguration.timeoutIntervalForResource = seconds
            return URLSession(configuration: actionConfiguration, delegate: RejectRedirects(), delegateQueue: nil)
        }
        arrayStateSession = actionSession(seconds: 30)
        parityActionSession = actionSession(seconds: 10)
    }

    func dashboard(
        for profile: ServerProfile, deadline: ArrayOperationDeadline = .init(seconds: 15),
        allowsFallback: Bool = true
    ) async throws -> DashboardReading {
        try await deadline.run {
            let request = try Self.request(for: profile, query: Self.arrayDashboardQuery)
            let (data, status) = try await execute(request, deadline: deadline)
            if allowsFallback, Self.allowsDashboardFallback(data: data, status: status) {
                let (base, baseStatus) = try await execute(Self.request(for: profile), deadline: deadline)
                return try Self.reading(from: base, statusCode: baseStatus, includesManagement: false)
            }
            return try Self.reading(from: data, statusCode: status)
        }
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

    func storageDetail(for profile: ServerProfile) async throws -> StorageDetailReading {
        let query = """
            query FunraidStorageDetail {
              array {
                capacity { kilobytes { total used free } }
                disks { idx name status fsSize fsUsed fsFree numErrors }
                caches { idx name status fsSize fsUsed fsFree numErrors }
              }
            }
            """
        let (data, status) = try await execute(Self.request(for: profile, query: query))
        switch status {
        case 200, 400: break
        case 300..<400: throw UnraidError.redirected
        case 401: throw UnraidError.rejectedKey
        case 403: throw StorageDetailError.permissionRequired
        default: throw StorageDetailError.unavailable
        }
        guard let response = try? JSONDecoder().decode(StorageDetailResponse.self, from: data) else {
            throw StorageDetailError.unavailable
        }
        return try response.reading(acceptData: status == 200)
    }

    func parityHistory(for profile: ServerProfile, deadline: ArrayOperationDeadline? = nil) async throws -> ParityHistoryReading {
        let query = "query FunraidParityHistory { parityHistory { date status duration errors } }"
        let response = try await featureResponse(
            ParityHistoryResponse.self, for: profile, query: query,
            permission: ParityHistoryError.permissionRequired, unavailable: ParityHistoryError.unavailable,
            deadline: deadline
        )
        return try response.envelope.reading(acceptData: response.acceptsData)
    }

    func notifications(for profile: ServerProfile) async throws -> NotificationsReading {
        let query = """
            query FunraidNotifications {
              notifications {
                overview { unread { total } archive { total } }
                unread: list(filter: { type: UNREAD, offset: 0, limit: 20 }) {
                  id title subject description importance timestamp
                }
                archive: list(filter: { type: ARCHIVE, offset: 0, limit: 20 }) {
                  id title subject description importance timestamp
                }
              }
            }
            """
        let response = try await featureResponse(
            NotificationsResponse.self, for: profile, query: query,
            permission: NotificationsReadError.permissionRequired, unavailable: NotificationsReadError.unavailable
        )
        return try response.envelope.reading(acceptData: response.acceptsData)
    }

    func moveNotification(_ move: NotificationMove, id: String, for profile: ServerProfile) async throws {
        let operation: (name: String, field: String, destination: String, missingPrefix: String) = switch move {
        case .archive:
            ("FunraidArchiveNotification", "archiveNotification", "ARCHIVE", "Could not find notification in unreads: ")
        case .markUnread:
            ("FunraidUnreadNotification", "unreadNotification", "UNREAD", "Could not find notification in archive: ")
        }
        let query = """
            mutation \(operation.name)($id: PrefixedID!) {
              \(operation.field)(id: $id) { id type }
            }
            """
        let request = try Self.request(for: profile, query: query, variables: NotificationActionVariables(id: id))
        let data: Data
        let status: Int
        do {
            try Task.checkCancellation()
            (data, status) = try await execute(request)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw NotificationActionError.unconfirmed
        }
        let response = try? JSONDecoder().decode(NotificationMoveResponse.self, from: data)
        let errors = response?.errors ?? []
        if status == 401 || errors.contains(where: { $0.code == "UNAUTHENTICATED" }) {
            throw UnraidError.rejectedKey
        }
        if status == 403 { throw NotificationActionError.permissionRequired }
        guard status == 200 || status == 400 else { throw NotificationActionError.unconfirmed }

        let path: [GraphQLPath] = [.field(operation.field)]
        if errors.contains(where: { $0.deniesAccess && $0.affects(path) }) {
            throw NotificationActionError.permissionRequired
        }
        if errors.contains(where: {
            $0.path == path && ($0.code == "NOT_FOUND" || $0.message?.hasPrefix(operation.missingPrefix) == true)
        }) {
            throw NotificationActionError.staleSource
        }
        guard status == 200, !errors.contains(where: { $0.affects(path) || $0.path?.starts(with: path) == true }),
              let moved = response?.data?[operation.field]?.value,
              moved.id == id, moved.type == operation.destination else {
            throw NotificationActionError.unconfirmed
        }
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
        let (data, status) = try await execute(Self.request(for: profile, query: query), dockerTimeout: .standard)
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

    func checkDockerUpdates(for profile: ServerProfile) async throws {
        let (response, acceptsData) = try await featureResponse(
            DockerUpdateCheckResponse.self, for: profile,
            query: "mutation FunraidCheckDockerUpdates { refreshDockerDigests }",
            permission: DockerUpdateCheckError.writePermissionRequired,
            unavailable: DockerUpdateCheckError.unconfirmed,
            dockerTimeout: .update
        )
        let errors = response.errors ?? []
        if errors.contains(where: { $0.code == "UNAUTHENTICATED" }) {
            throw UnraidError.rejectedKey
        }
        if errors.contains(where: { $0.deniesAccess && ($0.path == nil || $0.path == ["refreshDockerDigests"]) }) {
            throw DockerUpdateCheckError.writePermissionRequired
        }
        if errors.count == 1, let error = errors.first, response.data == nil, error.path == nil,
           error.code == nil || error.code == "GRAPHQL_VALIDATION_FAILED",
           error.message?.hasPrefix("Cannot query field \"refreshDockerDigests\" on type \"Mutation\".") == true {
            throw DockerUpdateCheckError.unavailable
        }
        guard acceptsData, errors.isEmpty, let acknowledged = response.data?.refreshDockerDigests?.value else {
            throw DockerUpdateCheckError.unconfirmed
        }
        guard acknowledged else { throw DockerUpdateCheckError.serverFailure }
    }

    func performDockerAction(_ action: DockerAction, id: String, for profile: ServerProfile) async throws -> DockerAcknowledgment {
        let fields = action == .update ? "id names state imageId" : "id state"
        let query = """
            mutation \(action.operation)($id: PrefixedID!) {
              docker { \(action.field)(id: $id) { \(fields) } }
            }
            """
        let (response, acceptsData) = try await featureResponse(
            DockerMutationResponse.self, for: profile, query: query, variables: DockerActionVariables(id: id),
            permission: DockerActionError.writePermissionRequired, unavailable: DockerActionError.unconfirmed,
            dockerTimeout: action == .update ? .update : .standard
        )
        if response.errors?.contains(where: { $0.code == "UNAUTHENTICATED" }) == true {
            throw UnraidError.rejectedKey
        }
        let path: [GraphQLPath] = ["docker", .field(action.field)]
        if response.errors?.contains(where: { $0.deniesAccess && ($0.path == ["docker"] || $0.path == path) }) == true {
            throw DockerActionError.writePermissionRequired
        }
        guard acceptsData,
              let container = response.data?.docker?[action.field]?.value,
              let returnedID = DockerContainer.nonblank(response.available(container.id?.value, at: path + ["id"])) else {
            throw DockerActionError.unconfirmed
        }
        let state = DockerContainer.State(apiValue: response.available(container.state?.value, at: path + ["state"]))
        let name = DockerContainer.normalizedPrimaryName(response.available(
            container.names?.value?.first?.value, at: path + ["names", .index(0)]
        ))
        let imageID = DockerContainer.nonblank(response.available(container.imageId?.value, at: path + ["imageId"]))
        let isComplete = response.errors?.isEmpty != false && state != .unknown &&
            (action != .update || imageID != nil)
        if action == .update {
            // Preserve an exact replacement identity even when the response lacks verification evidence.
            guard name != nil else { throw DockerActionError.unconfirmed }
        } else if !isComplete {
            throw DockerActionError.unconfirmed
        }
        return DockerAcknowledgment(id: returnedID, primaryName: name, imageID: imageID, isComplete: isComplete)
    }

    private func execute(
        _ request: URLRequest, dockerTimeout: DockerTimeout? = nil,
        arrayAction: ArrayManagementAction? = nil, deadline: ArrayOperationDeadline? = nil
    ) async throws -> (Data, Int) {
        try Task.checkCancellation()
        var request = request
        if let dockerTimeout { request.timeoutInterval = dockerTimeout.rawValue }
        if let deadline { request.timeoutInterval = try deadline.remaining() }
        let session = if let arrayAction {
            arrayAction.isArrayTransition ? arrayStateSession : parityActionSession
        } else {
            dockerTimeout == .update ? dockerUpdateSession : self.session
        }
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

    func featureResponse<Envelope: Decodable>(
        _ type: Envelope.Type, for profile: ServerProfile, query: String, variables: (any Encodable)? = nil,
        permission: any Error, unavailable: any Error,
        maxResponseBytes: Int? = nil, dockerTimeout: DockerTimeout? = nil,
        arrayAction: ArrayManagementAction? = nil, deadline: ArrayOperationDeadline? = nil
    ) async throws -> (envelope: Envelope, acceptsData: Bool) {
        let request = try Self.request(for: profile, query: query, variables: variables)
        let (data, status): (Data, Int)
        if let deadline {
            (data, status) = try await deadline.run {
                try await execute(request, dockerTimeout: dockerTimeout, arrayAction: arrayAction, deadline: deadline)
            }
        } else {
            (data, status) = try await execute(request, dockerTimeout: dockerTimeout)
        }
        switch status {
        case 200, 400: break
        case 300..<400: throw UnraidError.redirected
        case 401: throw UnraidError.rejectedKey
        case 403: throw permission
        default: throw unavailable
        }
        if let maxResponseBytes, data.count > maxResponseBytes { throw unavailable }
        guard let envelope = try? JSONDecoder().decode(type, from: data) else { throw unavailable }
        return (envelope, status == 200)
    }

    static func request(for profile: ServerProfile) throws -> URLRequest {
        try request(for: profile, query: dashboardQuery)
    }

    private static func request(
        for profile: ServerProfile, query: String, variables: (any Encodable)? = nil
    ) throws -> URLRequest {
        var request = URLRequest(url: profile.graphQLEndpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(profile.apiKey, forHTTPHeaderField: "x-api-key")
        request.httpBody = try JSONEncoder().encode(Operation(query: query, variables: variables))
        return request
    }

    static func reading(
        from data: Data, statusCode: Int, fetchedAt: Date = .now, includesManagement: Bool = true
    ) throws -> DashboardReading {
        switch statusCode {
        case 200, 400: break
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
        if statusCode == 400 {
            throw failures.contains(where: \.deniesAccess)
                ? UnraidError.insufficientPermissions : UnraidError.unexpectedResponse
        }

        let variables = result.data?.vars?.value
        let storage = result.data?.array?.value
        let name = nonEmpty(result.available(variables?.name?.value, at: ["vars", "name"]))
        let version = nonEmpty(result.available(variables?.version?.value, at: ["vars", "version"]))
        let array = ArrayReading(
            state: result.available(storage?.state?.value, at: ["array", "state"]),
            arrayColor: result.available(variables?.mdColor?.value, at: ["vars", "mdColor"]),
            missingCount: result.available(variables?.mdNumMissing?.value, at: ["vars", "mdNumMissing"]),
            disabledCount: result.available(variables?.mdNumDisabled?.value, at: ["vars", "mdNumDisabled"]),
            dataDrives: result.drives(storage?.disks?.value, field: "disks", slot: DiskSlot.data),
            parityDrives: result.drives(storage?.parities?.value, field: "parities", slot: DiskSlot.parity),
            management: includesManagement ? result.managementEvidence : nil
        )
        let parityCheck = ParityCheckStatus(
            apiStatus: result.available(storage?.parityCheckStatus?.value?.status?.value, at: ["array", "parityCheckStatus", "status"]),
            resyncAction: result.available(variables?.mdResyncAction?.value, at: ["vars", "mdResyncAction"]),
            resyncPosition: result.available(variables?.mdResyncPos?.value, at: ["vars", "mdResyncPos"]),
            resyncDeltaTime: result.available(variables?.mdResyncDt?.value, at: ["vars", "mdResyncDt"])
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

    static func nonEmpty(_ value: String?) -> String? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
            return nil
        }
        return value
    }

    private enum DockerOptionalField: String, CaseIterable {
        case iconUrl
        case isUpdateAvailable
        case webUiUrl
        case imageId
        case isOrphaned
    }

    private static func rejectedDockerFields(in errors: [GraphQLFailure]?) -> Set<DockerOptionalField>? {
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

    private static let arrayDashboardQuery = """
        query FunraidDashboard {
          vars {
            name version mdColor mdNumMissing mdNumDisabled mdResyncAction mdResyncPos mdResyncDt
            mdState fsState startMode mdResync mdResyncCorr mdResyncSize
            sbSynced sbSynced2 sbSyncExit sbClean configValid configError
            mdNumDisks mdNumInvalid mdNumNew mdNumErased
          }
          array {
            state
            disks { idx status memberID: id }
            parities { idx status memberID: id }
            parityCheckStatus { status date }
          }
        }
        """

    private static func allowsDashboardFallback(data: Data, status: Int) -> Bool {
        guard status == 200 || status == 400,
              let errors = try? JSONDecoder().decode(Response.self, from: data).errors,
              !errors.isEmpty else { return false }
        let addedFields = [
            "Vars": ["mdState", "fsState", "startMode", "mdResync", "mdResyncCorr", "mdResyncSize",
                     "sbSynced", "sbSynced2", "sbSyncExit", "sbClean", "configValid", "configError",
                     "mdNumDisks", "mdNumInvalid", "mdNumNew", "mdNumErased"],
            "ArrayDisk": ["id"], "ParityCheck": ["date"]
        ]
        return errors.allSatisfy { failure in
            guard failure.code == "GRAPHQL_VALIDATION_FAILED", let message = failure.message else { return false }
            return addedFields.contains { type, fields in
                fields.contains { message.hasPrefix("Cannot query field \"\($0)\" on type \"\(type)\".") }
            }
        }
    }

    private struct Operation: Encodable {
        let query: String
        let variables: (any Encodable)?

        private enum CodingKeys: String, CodingKey { case query, variables }

        func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(query, forKey: .query)
            if let variables {
                try container.encode(variables, forKey: .variables)
            }
        }
    }

    private struct NotificationActionVariables: Encodable {
        let id: String
    }

    private struct DockerUpdateCheckResponse: Decodable {
        let data: Values?
        let errors: [GraphQLFailure]?

        struct Values: Decodable {
            let refreshDockerDigests: Tolerant<Bool>?
        }
    }

    private struct DockerActionVariables: Encodable {
        let id: String
    }

    private struct DockerMutationResponse: Decodable {
        let data: Values?
        let errors: [GraphQLFailure]?

        func available<Value>(_ value: Value?, at path: [GraphQLPath]) -> Value? {
            GraphQLFailure.available(value, at: path, errors: errors)
        }

        struct Values: Decodable {
            let docker: [String: Tolerant<Container>]?
        }

        struct Container: Decodable {
            let id: Tolerant<String>?
            let names: Tolerant<[Tolerant<String>]>?
            let state: Tolerant<String>?
            let imageId: Tolerant<String>?
        }
    }

    // Decode one value or record without discarding its siblings if its type is unexpected.
    struct Tolerant<Value: Decodable>: Decodable {
        let value: Value?

        init(from decoder: any Decoder) throws {
            let container = try decoder.singleValueContainer()
            value = try? container.decode(Value.self)
        }
    }

    private static func timestamp(_ string: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: string) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: string)
    }


    private struct NotificationsResponse: Decodable {
        let data: Values?
        let errors: [GraphQLFailure]?

        func reading(acceptData: Bool) throws -> NotificationsReading {
            if errors?.contains(where: { $0.code == "UNAUTHENTICATED" }) == true {
                throw UnraidError.rejectedKey
            }
            let node = acceptData ? data?.notifications : nil
            let unread = page(node?.unread?.value, total: node?.overview?.value?.unread?.value?.total?.value, alias: "unread")
            let archive = page(node?.archive?.value, total: node?.overview?.value?.archive?.value?.total?.value, alias: "archive")
            if unread == nil, archive == nil {
                if errors?.contains(where: {
                    $0.deniesAccess && ($0.affects(["notifications", "unread"]) || $0.affects(["notifications", "archive"]))
                }) == true {
                    throw NotificationsReadError.permissionRequired
                }
                throw NotificationsReadError.unavailable
            }
            return NotificationsReading(unread: unread, archive: archive, fetchedAt: .now)
        }

        private func page(_ entries: [Tolerant<Entry>]?, total: Int?, alias: GraphQLPath) -> NotificationPage? {
            let listPath: [GraphQLPath] = ["notifications", alias]
            guard let entries = available(entries, at: listPath) else { return nil }
            var isPartial = errors?.contains { $0.path?.starts(with: listPath) == true } ?? false
            if entries.isEmpty, isPartial { return nil }
            var ids: Set<String> = []
            let sorted = entries.enumerated().compactMap { index, entry -> ServerNotification? in
                let path = listPath + [.index(index)]
                guard let entry = entry.value, let id = available(entry.id?.value, at: path + ["id"]),
                      UnraidClient.nonEmpty(id) != nil, ids.insert(id).inserted else {
                    isPartial = true
                    return nil
                }
                let heading = UnraidClient.nonEmpty(available(entry.subject?.value, at: path + ["subject"]))
                    ?? UnraidClient.nonEmpty(available(entry.title?.value, at: path + ["title"]))
                let description = available(entry.description?.value, at: path + ["description"])
                let body = UnraidClient.nonEmpty(description).flatMap { $0 == heading ? nil : $0 }
                let date = available(entry.timestamp?.value, at: path + ["timestamp"]).flatMap(UnraidClient.timestamp)
                let severity = ServerNotification.Severity(apiValue: available(entry.importance?.value, at: path + ["importance"]))
                if heading == nil || description == nil || date == nil || severity == .unknown { isPartial = true }
                return ServerNotification(id: id, heading: heading ?? "Notification", body: body, date: date, severity: severity)
            }.sorted { left, right in
                switch (left.date, right.date) {
                case let (left?, right?): return left > right
                case (.some, .none): return true
                default: return false
                }
            }
            guard entries.isEmpty || !sorted.isEmpty else { return nil }
            let rows = Array(sorted.prefix(20))
            let totalPath: [GraphQLPath] = ["notifications", "overview", alias, "total"]
            let validTotal = available(total, at: totalPath).flatMap { value in
                value >= sorted.count && (!rows.isEmpty || value == 0) ? value : nil
            }
            return NotificationPage(rows: rows, total: validTotal, isPartial: isPartial)
        }

        private func available<Value>(_ value: Value?, at path: [GraphQLPath]) -> Value? {
            GraphQLFailure.available(value, at: path, errors: errors)
        }

        struct Values: Decodable {
            let notifications: Node?
        }

        struct Node: Decodable {
            let overview: Tolerant<Overview>?
            let unread: Tolerant<[Tolerant<Entry>]>?
            let archive: Tolerant<[Tolerant<Entry>]>?
        }

        struct Overview: Decodable {
            let unread: Tolerant<Count>?
            let archive: Tolerant<Count>?

            struct Count: Decodable {
                let total: Tolerant<Int>?
            }
        }

        struct Entry: Decodable {
            let id: Tolerant<String>?
            let title: Tolerant<String>?
            let subject: Tolerant<String>?
            let description: Tolerant<String>?
            let importance: Tolerant<String>?
            let timestamp: Tolerant<String>?
        }
    }

    private struct NotificationMoveResponse: Decodable {
        let data: [String: Tolerant<MovedNotification>]?
        let errors: [GraphQLFailure]?

        struct MovedNotification: Decodable {
            let id: String
            let type: String
        }
    }

    private struct ParityHistoryResponse: Decodable {
        let data: Values?
        let errors: [GraphQLFailure]?

        func reading(acceptData: Bool) throws -> ParityHistoryReading {
            let listPath: [GraphQLPath] = ["parityHistory"]
            if errors?.contains(where: { $0.code == "UNAUTHENTICATED" }) == true {
                throw UnraidError.rejectedKey
            }
            if errors?.contains(where: {
                ($0.code == "FORBIDDEN" || $0.code == "UNAUTHORIZED") && $0.affects(listPath)
            }) == true {
                throw ParityHistoryError.permissionRequired
            }
            guard acceptData, let records = available(data?.parityHistory, at: listPath) else {
                throw ParityHistoryError.unavailable
            }
            if records.isEmpty, errors?.contains(where: { $0.path?.starts(with: listPath) == true }) == true {
                throw ParityHistoryError.unavailable
            }

            var occurrences: [Date: Int] = [:]
            let dated = records.enumerated().compactMap { index, record -> ParityHistoryRow? in
                let path = listPath + [.index(index)]
                guard let record = record.value,
                      let date = available(record.date?.value, at: path + ["date"]).flatMap(UnraidClient.timestamp) else {
                    return nil
                }
                let occurrence = occurrences[date, default: 0]
                occurrences[date] = occurrence + 1
                let status = ParityHistoryRow.Status(apiValue: available(record.status?.value, at: path + ["status"]))
                let duration = nonnegative(available(record.duration?.value, at: path + ["duration"]))
                let count = nonnegative(available(record.errors?.value, at: path + ["errors"]))
                return ParityHistoryRow(id: .init(date: date, occurrence: occurrence), status: status,
                                        durationSeconds: duration, reportedErrors: count)
            }
            let rows = Array(dated.sorted { $0.date > $1.date }.prefix(20))
            let missingDetails = rows.contains { $0.status == .unknown || $0.durationSeconds == nil || $0.reportedErrors == nil }
            let isPartial = !rows.isEmpty && (dated.count != records.count || missingDetails)
            return ParityHistoryReading(rows: rows, datedCount: dated.count, hasReportedRecords: !records.isEmpty,
                                        isPartial: isPartial, fetchedAt: .now)
        }

        private func available<Value>(_ value: Value?, at path: [GraphQLPath]) -> Value? {
            GraphQLFailure.available(value, at: path, errors: errors)
        }

        private func nonnegative(_ value: Int?) -> Int? {
            value.flatMap { $0 >= 0 ? $0 : nil }
        }

        struct Values: Decodable {
            let parityHistory: [Tolerant<Record>]?
        }

        struct Record: Decodable {
            let date: Tolerant<String>?
            let status: Tolerant<String>?
            let duration: Tolerant<Int>?
            let errors: Tolerant<Int>?
        }
    }

    private struct StorageDetailResponse: Decodable {
        let data: Values?
        let errors: [GraphQLFailure]?

        func reading(acceptData: Bool) throws -> StorageDetailReading {
            if errors?.contains(where: { $0.code == "UNAUTHENTICATED" }) == true {
                throw UnraidError.rejectedKey
            }
            if errors?.contains(where: {
                ($0.code == "FORBIDDEN" || $0.code == "UNAUTHORIZED") && $0.affects(["array"])
            }) == true {
                throw StorageDetailError.permissionRequired
            }
            guard acceptData, let array = available(data?.array, at: ["array"]) else {
                throw StorageDetailError.unavailable
            }

            var isPartial = errors?.contains { $0.path?.starts(with: ["array"]) == true } ?? false
            let dataRows = devices(array.disks?.value, group: "disks", label: "Data", partial: &isPartial)
            let poolRows = devices(array.caches?.value, group: "caches", label: "Pool", partial: &isPartial)
            let capacity = arrayCapacity(array.capacity?.value?.kilobytes?.value, dataRows: dataRows,
                                         rawCount: array.disks?.value?.count)
            guard capacity != nil || dataRows != nil || poolRows != nil else {
                throw StorageDetailError.unavailable
            }
            if capacity?.usedBytes == nil || capacity?.freeBytes == nil { isPartial = true }
            return StorageDetailReading(capacity: capacity, dataDrives: dataRows, poolDevices: poolRows,
                                        isPartial: isPartial, fetchedAt: .now)
        }

        private func arrayCapacity(
            _ summary: CapacityFields?, dataRows: [StorageDevice]?, rawCount: Int?
        ) -> StorageCapacity? {
            guard let summary, let dataRows, !dataRows.isEmpty, dataRows.count == rawCount,
                  dataRows.allSatisfy({ $0.capacity != nil }) else { return nil }
            let path: [GraphQLPath] = ["array", "capacity", "kilobytes"]
            let total = decimalKB(available(summary.total?.value, at: path + ["total"]))
            let used = dataRows.allSatisfy { $0.capacity?.usedBytes != nil }
                ? decimalKB(available(summary.used?.value, at: path + ["used"])) : nil
            let free = dataRows.allSatisfy { $0.capacity?.freeBytes != nil }
                ? decimalKB(available(summary.free?.value, at: path + ["free"])) : nil
            return StorageCapacity(totalKB: total, usedKB: used, freeKB: free)
        }

        private func devices(
            _ items: [Tolerant<Device>]?, group: String, label: String, partial: inout Bool
        ) -> [StorageDevice]? {
            let listPath: [GraphQLPath] = ["array", .field(group)]
            guard let items = available(items, at: listPath) else {
                partial = true
                return nil
            }
            if items.isEmpty {
                if errors?.contains(where: { $0.path?.starts(with: listPath) == true }) == true {
                    partial = true
                    return nil
                }
                return []
            }
            var indices: Set<Int> = []
            let result = items.enumerated().compactMap { offset, item -> StorageDevice? in
                let path = listPath + [.index(offset)]
                guard let item = item.value, let index = available(item.idx?.value, at: path + ["idx"]),
                      index >= 0, indices.insert(index).inserted else {
                    partial = true
                    return nil
                }
                let capacity = StorageCapacity(
                    totalKB: available(item.fsSize?.value, at: path + ["fsSize"]),
                    usedKB: available(item.fsUsed?.value, at: path + ["fsUsed"]),
                    freeKB: available(item.fsFree?.value, at: path + ["fsFree"])
                )
                let name = UnraidClient.nonEmpty(available(item.name?.value, at: path + ["name"]))
                let status = UnraidClient.nonEmpty(available(item.status?.value, at: path + ["status"]))
                let count = available(item.numErrors?.value, at: path + ["numErrors"]).flatMap { $0 >= 0 ? $0 : nil }
                if name == nil || status == nil || count == nil
                    || capacity?.usedBytes == nil || capacity?.freeBytes == nil { partial = true }
                return StorageDevice(id: index, name: name ?? "\(label) slot \(index)",
                                     status: status, capacity: capacity, ioErrors: count)
            }.sorted { $0.id < $1.id }
            return result.isEmpty ? nil : result
        }

        private func available<Value>(_ value: Value?, at path: [GraphQLPath]) -> Value? {
            GraphQLFailure.available(value, at: path, errors: errors)
        }

        private func decimalKB(_ value: String?) -> Int64? {
            guard let value, value.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
            return Int64(value)
        }

        struct Values: Decodable {
            let array: ArrayValues?
        }

        struct ArrayValues: Decodable {
            let capacity: Tolerant<CapacityGroup>?
            let disks: Tolerant<[Tolerant<Device>]>?
            let caches: Tolerant<[Tolerant<Device>]>?
        }

        struct CapacityGroup: Decodable {
            let kilobytes: Tolerant<CapacityFields>?
        }

        struct CapacityFields: Decodable {
            let total: Tolerant<String>?
            let used: Tolerant<String>?
            let free: Tolerant<String>?
        }

        struct Device: Decodable {
            let idx: Tolerant<Int>?
            let name: Tolerant<String>?
            let status: Tolerant<String>?
            let fsSize: Tolerant<Int64>?
            let fsUsed: Tolerant<Int64>?
            let fsFree: Tolerant<Int64>?
            let numErrors: Tolerant<Int64>?
        }
    }

    private struct VirtualMachinesResponse: Decodable {
        let data: Values?
        let errors: [GraphQLFailure]?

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
            let listPath: [GraphQLPath] = ["vms", "domains"]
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

        private func available<Value>(_ value: Value?, at path: [GraphQLPath]) -> Value? {
            GraphQLFailure.available(value, at: path, errors: errors)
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
        let errors: [GraphQLFailure]?

        func reading(acceptData: Bool) throws -> PluginsReading {
            if errors?.contains(where: { $0.code == "UNAUTHENTICATED" }) == true {
                throw UnraidError.rejectedKey
            }
            let listPath: [GraphQLPath] = ["installedUnraidPlugins"]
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
        let errors: [GraphQLFailure]?

        func reading(acceptData: Bool) throws -> SharesReading {
            let listPath: [GraphQLPath] = ["shares"]
            if errors?.contains(where: { $0.code == "UNAUTHENTICATED" }) == true {
                throw UnraidError.rejectedKey
            }
            let denials = (errors ?? []).filter {
                ($0.code == "FORBIDDEN" || $0.code == "UNAUTHORIZED")
                    && ($0.affects(listPath) || $0.path?.starts(with: listPath) == true)
            }
            let needsPermission = !denials.isEmpty
            guard acceptData,
                  let items = GraphQLFailure.available(data?.shares, at: listPath, errors: errors) else {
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
                      let name = GraphQLFailure.available(item.name?.value, at: path + ["name"], errors: errors),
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

        private func bytes(_ kilobytes: Int64?, at path: [GraphQLPath]) -> Int64? {
            guard let kilobytes = GraphQLFailure.available(kilobytes, at: path, errors: errors),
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
        let errors: [GraphQLFailure]?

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

            let now = available(data?.info?.time, at: ["info", "time"]).flatMap(UnraidClient.timestamp)
            let boot = available(data?.info?.os?.uptime, at: ["info", "os", "uptime"]).flatMap(UnraidClient.timestamp)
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

        private func available<Value>(_ scalar: Tolerant<Value>?, at path: [GraphQLPath]) -> Value? {
            GraphQLFailure.available(scalar?.value, at: path, errors: errors)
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
        let errors: [GraphQLFailure]?

        func available<Value>(_ value: Value?, at path: [GraphQLPath]) -> Value? {
            GraphQLFailure.available(value, at: path, errors: errors)
        }

        var managementEvidence: ArrayManagementEvidence? {
            let vars = data?.vars?.value
            let storage = data?.array?.value
            let denied = (errors ?? []).filter(\.deniesAccess)
            let grants = Set(denied.compactMap { failure -> ArrayEvidenceGrant? in
                switch failure.path?.first {
                case .field("array"): .array
                case .field("vars"): .variables
                default: nil
                }
            })
            guard errors?.contains(where: { $0.path?.isEmpty != false }) != true else { return nil }
            guard vars?.fsState != nil || vars?.mdState != nil || !grants.isEmpty else { return nil }

            func variable<Value>(_ key: String, _ field: Tolerant<Value>?) -> Value? {
                available(field?.value, at: ["vars", .field(key)])
            }
            let parityPath: [GraphQLPath] = ["array", "parityCheckStatus"]
            let parity = storage?.parityCheckStatus?.value
            let status = available(parity?.status?.value, at: parityPath + ["status"])
            let position = Self.unsigned(variable("mdResyncPos", vars?.mdResyncPos))
            let work = ArrayDiskWork(
                resync: variable("mdResync", vars?.mdResync), position: position,
                interval: Self.unsigned(variable("mdResyncDt", vars?.mdResyncDt)),
                operation: ArrayDiskOperation(raw: variable("mdResyncAction", vars?.mdResyncAction)),
                parityStatus: status
            )
            let mode = ArrayOperatingMode(
                arrayState: available(storage?.state?.value, at: ["array", "state"]),
                mdState: variable("mdState", vars?.mdState), fileSystem: variable("fsState", vars?.fsState),
                startMode: variable("startMode", vars?.startMode)
            )
            let dataMembers = members(storage?.disks?.value, field: "disks", slot: DiskSlot.data)
            let parityMembers = members(storage?.parities?.value, field: "parities", slot: DiskSlot.parity)
            let combined = dataMembers.flatMap { disks in parityMembers.map { disks + $0 } }
            let config = ArrayConfigurationEvidence(
                valid: variable("configValid", vars?.configValid),
                reportsNoError: available(vars?.configError.isNull, at: ["vars", "configError"]) == true,
                clean: variable("sbClean", vars?.sbClean),
                memberCount: variable("mdNumDisks", vars?.mdNumDisks),
                missing: variable("mdNumMissing", vars?.mdNumMissing),
                disabled: variable("mdNumDisabled", vars?.mdNumDisabled),
                invalid: variable("mdNumInvalid", vars?.mdNumInvalid),
                new: variable("mdNumNew", vars?.mdNumNew),
                erased: variable("mdNumErased", vars?.mdNumErased)
            )
            let correcting: Bool? = switch variable("mdResyncCorr", vars?.mdResyncCorr) {
            case "0": false
            case "1": true
            default: nil
            }
            return ArrayManagementEvidence(
                mode: mode, work: work, position: position,
                size: variable("mdResyncSize", vars?.mdResyncSize),
                parity: ArrayParityEvidence(
                    status: status,
                    date: available(parity?.date.value, at: parityPath + ["date"]).flatMap(UnraidClient.timestamp),
                    dateIsExplicitlyNull: available(parity?.date.isNull, at: parityPath + ["date"]) == true,
                    started: variable("sbSynced", vars?.sbSynced), ended: variable("sbSynced2", vars?.sbSynced2),
                    exit: variable("sbSyncExit", vars?.sbSyncExit).flatMap { Int64($0) }, correcting: correcting
                ),
                configuration: config, members: combined, arrayColor: variable("mdColor", vars?.mdColor), grants: grants
            )
        }

        private static func unsigned(_ string: String?) -> Int64? {
            guard let string, string.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
            return Int64(string)
        }

        func drives(_ disks: [Tolerant<Disk>]?, field: String, slot: (Int) -> DiskSlot) -> [AttachedDrive]? {
            let listPath: [GraphQLPath] = ["array", .field(field)]
            return available(disks, at: listPath)?.enumerated().map { offset, disk in
                let path = listPath + [.index(offset)]
                let index = available(disk.value?.idx?.value, at: path + ["idx"]).flatMap { $0 >= 0 ? $0 : nil }
                return AttachedDrive(slot: index.map(slot), status: available(disk.value?.status?.value, at: path + ["status"]))
            }
        }

        private func members(_ disks: [Tolerant<Disk>]?, field: String, slot: (Int) -> DiskSlot) -> [ArrayMember]? {
            let listPath: [GraphQLPath] = ["array", .field(field)]
            guard let disks = available(disks, at: listPath),
                  errors?.contains(where: { $0.path?.starts(with: listPath) == true }) != true else { return nil }
            var members: [(Int, ArrayMember)] = []
            for disk in disks {
                guard let item = disk.value, let index = item.idx?.value,
                      (field == "disks" ? (1...28).contains(index) : [0, 29].contains(index)),
                      let identity = UnraidClient.nonEmpty(item.memberID?.value),
                      let status = UnraidClient.nonEmpty(item.status?.value) else { return nil }
                members.append((index, ArrayMember(slot: slot(index), identity: identity, status: status)))
            }
            return members.sorted { $0.0 < $1.0 }.map { $0.1 }
        }

        func dockerReading(for serverOrigin: URL) throws -> DockerReading {
            let listPath: [GraphQLPath] = ["docker", "containers"]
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
                guard let row, let id = DockerContainer.nonblank(available(row.id, at: path + ["id"])),
                      ids.insert(id).inserted else {
                    isPartial = true
                    return nil
                }
                let names = available(row.names, at: path + ["names"]) ?? []
                let name = names.lazy.compactMap { candidate -> String? in
                    guard let candidate = UnraidClient.nonEmpty(candidate) else { return nil }
                    return UnraidClient.nonEmpty(candidate.hasPrefix("/") ? String(candidate.dropFirst()) : candidate)
                }.first ?? "Unnamed container"
                let iconURL = available(row.iconUrl?.value, at: path + ["iconUrl"]).flatMap {
                    URL(string: $0, encodingInvalidCharacters: false)
                }
                return DockerContainer(
                    id: id,
                    name: name,
                    state: .init(apiValue: available(row.state, at: path + ["state"])),
                    update: .init(available: available(row.isUpdateAvailable?.value, at: path + ["isUpdateAvailable"])),
                    autostart: .init(enabled: available(row.autoStart, at: path + ["autoStart"])),
                    iconURL: iconURL.flatMap { DockerContainer.permitsIconURL($0, serverOrigin: serverOrigin) ? $0 : nil },
                    primaryName: DockerContainer.normalizedPrimaryName(names.first ?? nil),
                    webUIURL: available(row.webUiUrl?.value, at: path + ["webUiUrl"]).flatMap(DockerContainer.webUIURL(from:)),
                    imageID: DockerContainer.nonblank(available(row.imageId?.value, at: path + ["imageId"])),
                    isOrphaned: available(row.isOrphaned?.value, at: path + ["isOrphaned"])
                )
            }.sorted {
                let order = $0.name.localizedStandardCompare($1.name)
                return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
            }
            guard !containers.isEmpty else { throw DockerReadError.unavailable }
            return DockerReading(containers: containers, isPartial: isPartial, fetchedAt: .now)
        }

        struct Values: Decodable {
            let vars: Tolerant<Variables>?
            let array: Tolerant<Storage>?
            let docker: Docker?
        }

        struct Docker: Decodable {
            let containers: [Container?]?

            struct Container: Decodable {
                let id: String?
                let names: [String?]?
                let state: String?
                let autoStart: Bool?
                let iconUrl: Tolerant<String>?
                let isUpdateAvailable: Tolerant<Bool>?
                let webUiUrl: Tolerant<String>?
                let imageId: Tolerant<String>?
                let isOrphaned: Tolerant<Bool>?
            }
        }

        struct Variables: Decodable {
            let name: Tolerant<String>?
            let version: Tolerant<String>?
            let mdColor: Tolerant<String>?
            let mdNumMissing: Tolerant<Int>?
            let mdNumDisabled: Tolerant<Int>?
            let mdResyncAction: Tolerant<String>?
            let mdResyncPos: Tolerant<String>?
            let mdResyncDt: Tolerant<String>?
            let mdState: Tolerant<String>?
            let fsState: Tolerant<String>?
            let startMode: Tolerant<String>?
            let mdResync: Tolerant<Int>?
            let mdResyncSize: Tolerant<Int64>?
            let mdResyncCorr: Tolerant<String>?
            let sbSynced: Tolerant<Int>?
            let sbSynced2: Tolerant<Int>?
            let sbSyncExit: Tolerant<String>?
            let sbClean: Tolerant<Bool>?
            let configValid: Tolerant<Bool>?
            let configError: DashboardNullableString
            let mdNumDisks: Tolerant<Int>?
            let mdNumInvalid: Tolerant<Int>?
            let mdNumNew: Tolerant<Int>?
            let mdNumErased: Tolerant<Int>?
        }

        struct Storage: Decodable {
            let state: Tolerant<String>?
            let disks: Tolerant<[Tolerant<Disk>]>?
            let parities: Tolerant<[Tolerant<Disk>]>?
            let parityCheckStatus: Tolerant<ParityCheck>?

            struct ParityCheck: Decodable {
                let status: Tolerant<String>?
                let date: DashboardNullableString
            }
        }

        struct Disk: Decodable {
            let idx: Tolerant<Int>?
            let status: Tolerant<String>?
            let memberID: Tolerant<String>?
        }
    }

    struct GraphQLFailure: Decodable {
        let path: [GraphQLPath]?
        let extensions: Extensions?
        let message: String?

        var code: String? { extensions?.code }
        var deniesAccess: Bool { code == "FORBIDDEN" || code == "UNAUTHORIZED" }

        var deniesDockerList: Bool {
            deniesAccess && (path == ["docker"] || path == ["docker", "containers"])
        }

        func affects(_ location: [GraphQLPath]) -> Bool {
            location.starts(with: path ?? [])
        }

        static func available<Value>(_ value: Value?, at path: [GraphQLPath], errors: [GraphQLFailure]?) -> Value? {
            if errors?.contains(where: { $0.affects(path) }) == true { return nil }
            return value
        }

        struct Extensions: Decodable {
            let code: String?
        }
    }

    enum GraphQLPath: Decodable, Equatable, ExpressibleByStringLiteral {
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

private struct DashboardNullableString: Decodable {
    let value: String?
    let isNull: Bool

    init(value: String? = nil, isNull: Bool = false) {
        self.value = value
        self.isNull = isNull
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        value = try? container.decode(String.self)
        isNull = container.decodeNil()
    }
}

private extension KeyedDecodingContainer {
    func decode(_ type: DashboardNullableString.Type, forKey key: Key) throws -> DashboardNullableString {
        if !contains(key) { return DashboardNullableString() }
        if try decodeNil(forKey: key) { return DashboardNullableString(isNull: true) }
        return try decodeIfPresent(type, forKey: key) ?? DashboardNullableString()
    }
}
