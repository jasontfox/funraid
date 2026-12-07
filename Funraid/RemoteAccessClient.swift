import Foundation

extension UnraidClient {
    func readRemoteAccess(for profile: ServerProfile) async throws -> RemoteAccessReading {
        let response = try await featureResponse(
            RemoteAccessResponse.self, for: profile,
            query: "query FunraidRemoteAccess { remoteAccess { accessType forwardType } }",
            permission: RemoteAccessReadError.permissionRequired, unavailable: RemoteAccessReadError.unavailable
        )
        return try response.envelope.reading(acceptsData: response.acceptsData)
    }

    private struct RemoteAccessResponse: Decodable {
        let data: Values?
        let errors: [GraphQLFailure]?

        func reading(acceptsData: Bool) throws -> RemoteAccessReading {
            let path: [GraphQLPath] = ["remoteAccess"]
            let relevant = errors?.filter { $0.affects(path) || $0.path?.starts(with: path) == true } ?? []
            if relevant.contains(where: { $0.code == "UNAUTHENTICATED" }) { throw UnraidError.rejectedKey }
            if relevant.contains(where: { $0.code == "FORBIDDEN" || $0.code == "UNAUTHORIZED" }) {
                throw RemoteAccessReadError.permissionRequired
            }

            let settings = data?.remoteAccess?.value
            if settings == nil, relevant.contains(where: { error in
                error.path == nil
                    && error.code == "GRAPHQL_VALIDATION_FAILED"
                    && error.message?.hasPrefix("Cannot query field \"remoteAccess\" on type \"Query\"") == true
            }) {
                return RemoteAccessReading(content: .unsupported, fetchedAt: .now)
            }
            guard acceptsData, let fields = GraphQLFailure.available(settings, at: path, errors: errors) else {
                throw RemoteAccessReadError.unavailable
            }

            let accessType = GraphQLFailure.available(fields.accessType?.value, at: path + ["accessType"], errors: errors)
            let forwardType = GraphQLFailure.available(fields.forwardType?.value, at: path + ["forwardType"], errors: errors)
            let mode = RemoteAccessMode(apiValue: accessType)
            let forwarding = mode.showsForwarding ? RemoteForwardingMethod(apiValue: forwardType) : nil
            return RemoteAccessReading(content: .settings(mode: mode, forwarding: forwarding), fetchedAt: .now)
        }

        struct Values: Decodable {
            let remoteAccess: Tolerant<Settings>?
        }

        struct Settings: Decodable {
            let accessType: Tolerant<String>?
            let forwardType: Tolerant<String>?
        }
    }
}
