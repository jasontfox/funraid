import Foundation

extension UnraidClient {
    func checkDescriptionArrayState(for profile: ServerProfile) async throws {
        let response = try await featureResponse(
            DescriptionResponse.self, for: profile, query: "query FunraidDescriptionArrayState { array { state } }",
            permission: ServerDescriptionError.permissionRequired("ARRAY:READ_ANY"),
            unavailable: ServerDescriptionError.arrayUnavailable
        )
        let valid = try response.envelope.validate(field: "array", grant: "ARRAY:READ_ANY")
        guard response.acceptsData, valid, let state = response.envelope.data?.array?.value?.state else {
            throw ServerDescriptionError.arrayUnavailable
        }
        guard state == "STARTED" else { throw ServerDescriptionError.arrayNotStarted }
    }

    func updateServerDescription(_ description: String, name: String, for profile: ServerProfile) async throws {
        let response = try await featureResponse(
            DescriptionResponse.self, for: profile,
            query: """
                mutation FunraidUpdateDescription($name: String!, $comment: String!) {
                  updateServerIdentity(name: $name, comment: $comment) { name comment }
                }
                """,
            permission: ServerDescriptionError.permissionRequired("SERVERS:UPDATE_ANY"),
            unavailable: ServerDescriptionError.unconfirmed,
            variables: DescriptionVariables(name: name, comment: description)
        )
        let valid = try response.envelope.validate(field: "updateServerIdentity", grant: "SERVERS:UPDATE_ANY")
        let identity = response.envelope.data?.updateServerIdentity?.value
        guard response.acceptsData, valid, ServerIdentity.exactlyMatches(identity?.name, name),
              ServerIdentity.exactlyMatches(identity?.comment, description) else {
            throw ServerDescriptionError.unconfirmed
        }
    }

    private struct DescriptionVariables: Encodable {
        let name: String
        let comment: String
    }

    private struct DescriptionResponse: Decodable {
        let errors: [GraphQLFailure]?
        let data: Values?

        func validate(field: String, grant: String) throws -> Bool {
            let path: [GraphQLPath] = [.field(field)]
            let relevant = errors?.filter { $0.affects(path) || $0.path?.starts(with: path) == true } ?? []
            if relevant.contains(where: { $0.code == "UNAUTHENTICATED" }) { throw UnraidError.rejectedKey }
            if relevant.contains(where: \.deniesAccess) { throw ServerDescriptionError.permissionRequired(grant) }
            return relevant.isEmpty
        }

        struct Values: Decodable {
            let array: Tolerant<ArrayFields>?
            let updateServerIdentity: Tolerant<IdentityFields>?
        }

        struct ArrayFields: Decodable {
            let state: String?
        }

        struct IdentityFields: Decodable {
            let name: String?
            let comment: String?
        }
    }

    func readServerSettings(_ group: ServerSettingsGroup, for profile: ServerProfile) async throws -> ServerSettingsReading {
        let operation: (root: String, query: String) = switch group {
        case .identity: ("vars", "query FunraidServerIdentity { vars { name comment sysModel } }")
        case .license: ("registration", "query FunraidRegistration { registration { type state expiration updateExpiration } }")
        case .time: ("systemTime", "query FunraidTimeSettings { systemTime { timeZone useNtp } }")
        case .roles: ("me", "query FunraidAPIRoles { me { roles } }")
        }
        let response = try await featureResponse(
            ServerSettingsResponse.self, for: profile, query: operation.query,
            permission: ServerSettingsReadError.permissionRequired(group),
            unavailable: ServerSettingsReadError.unavailable(group)
        )
        return try response.envelope.reading(group, at: [.field(operation.root)], acceptsData: response.acceptsData)
    }

    private struct ServerSettingsResponse: Decodable {
        let data: Values?
        let errors: [GraphQLFailure]?

        func reading(_ group: ServerSettingsGroup, at path: [GraphQLPath], acceptsData: Bool) throws -> ServerSettingsReading {
            let relevant = errors?.filter { $0.affects(path) || $0.path?.starts(with: path) == true } ?? []
            if relevant.contains(where: { $0.code == "UNAUTHENTICATED" }) { throw UnraidError.rejectedKey }
            let denials = relevant.filter(\.deniesAccess)
            if denials.contains(where: { group != .identity || !acceptsData || $0.affects(path) }) {
                throw ServerSettingsReadError.permissionRequired(group)
            }
            guard acceptsData, let values = available(data, at: path) else {
                if !denials.isEmpty { throw ServerSettingsReadError.permissionRequired(group) }
                throw ServerSettingsReadError.unavailable(group)
            }

            var isPartial = !relevant.isEmpty
            let content: ServerSettingsReading.Content
            switch group {
            case .identity:
                let fields = values.vars?.value
                let identity = ServerIdentity(
                    name: available(fields?.name?.value, at: path + ["name"]).flatMap { $0.isEmpty ? nil : $0 },
                    description: available(fields?.comment?.value, at: path + ["comment"]),
                    model: available(fields?.sysModel?.value, at: path + ["sysModel"])
                )
                guard identity.name != nil || identity.description != nil || identity.model != nil else {
                    if !denials.isEmpty { throw ServerSettingsReadError.permissionRequired(group) }
                    throw ServerSettingsReadError.unavailable(group)
                }
                isPartial = isPartial || !identity.isComplete
                content = .identity(identity)
            case .license:
                content = try license(values, at: path, partial: &isPartial)
            case .time:
                content = try time(values.systemTime?.value, at: path, partial: &isPartial)
            case .roles:
                content = try roles(values.me?.value?.roles?.value, at: path + ["roles"], partial: &isPartial)
            }
            return ServerSettingsReading(
                content: content, isPartial: isPartial, fetchedAt: .now, requiresPermission: !denials.isEmpty
            )
        }

        private func license(_ values: Values, at path: [GraphQLPath], partial: inout Bool) throws -> ServerSettingsReading.Content {
            if values.registrationIsNull, !partial { return .license(nil) }
            guard let fields = values.registration?.value else { throw ServerSettingsReadError.unavailable(.license) }
            let rawPlan = UnraidClient.nonEmpty(available(fields.type?.value, at: path + ["type"]))
            let rawState = UnraidClient.nonEmpty(available(fields.state?.value, at: path + ["state"]))
            let expiration = date(fields.expiration, at: path + ["expiration"], partial: &partial)
            let updateExpiration = date(fields.updateExpiration, at: path + ["updateExpiration"], partial: &partial)
            guard rawPlan != nil || rawState != nil || expiration != nil || updateExpiration != nil else {
                throw ServerSettingsReadError.unavailable(.license)
            }
            if rawPlan == nil || rawState == nil { partial = true }
            return .license(ServerLicense(
                plan: rawPlan.map { ServerLicense.planNames[$0] ?? $0 },
                state: rawState.map(ServerLicense.stateLabel),
                expiration: expiration,
                updateExpiration: updateExpiration
            ))
        }

        private func date(_ field: Tolerant<String>?, at path: [GraphQLPath], partial: inout Bool) -> Date? {
            guard let field else { return nil }
            guard let raw = available(field.value, at: path), raw.utf8.allSatisfy({ (48...57).contains($0) }),
                  let milliseconds = Int64(raw), milliseconds <= 253_402_300_799_999 else {
                partial = true
                return nil
            }
            return milliseconds == 0 ? nil : Date(timeIntervalSince1970: Double(milliseconds) / 1_000)
        }

        private func time(_ fields: TimeFields?, at path: [GraphQLPath], partial: inout Bool) throws -> ServerSettingsReading.Content {
            let zone = UnraidClient.nonEmpty(available(fields?.timeZone?.value, at: path + ["timeZone"]))
            let sync = available(fields?.useNtp?.value, at: path + ["useNtp"])
            guard zone != nil || sync != nil else { throw ServerSettingsReadError.unavailable(.time) }
            if zone == nil || sync == nil { partial = true }
            return .time(zone: zone, synchronizationEnabled: sync)
        }

        private func roles(_ values: [Tolerant<String>]?, at path: [GraphQLPath], partial: inout Bool) throws -> ServerSettingsReading.Content {
            guard let values = available(values, at: path), !values.isEmpty || !partial else {
                throw ServerSettingsReadError.unavailable(.roles)
            }
            var names: Set<String> = []
            for (index, value) in values.enumerated() {
                guard let role = UnraidClient.nonEmpty(available(value.value, at: path + [.index(index)])) else {
                    partial = true
                    continue
                }
                let label = ["ADMIN": "Admin", "CONNECT": "Connect", "GUEST": "Guest", "VIEWER": "Viewer"][role] ?? role
                names.insert(label)
            }
            guard values.isEmpty || !names.isEmpty else { throw ServerSettingsReadError.unavailable(.roles) }
            return .roles(names.sorted {
                let order = $0.localizedStandardCompare($1)
                return order == .orderedSame ? $0 < $1 : order == .orderedAscending
            })
        }

        private func available<Value>(_ value: Value?, at path: [GraphQLPath]) -> Value? {
            GraphQLFailure.available(value, at: path, errors: errors)
        }

        struct Values: Decodable {
            let vars: Tolerant<IdentityFields>?
            let registrationIsNull: Bool
            let registration: Tolerant<RegistrationFields>?
            let systemTime: Tolerant<TimeFields>?
            let me: Tolerant<RoleFields>?

            enum CodingKeys: String, CodingKey { case vars, registration, systemTime, me }

            init(from decoder: any Decoder) throws {
                let fields = try decoder.container(keyedBy: CodingKeys.self)
                vars = try fields.decodeIfPresent(Tolerant<IdentityFields>.self, forKey: .vars)
                registrationIsNull = fields.contains(.registration) ? try fields.decodeNil(forKey: .registration) : false
                registration = try fields.decodeIfPresent(Tolerant<RegistrationFields>.self, forKey: .registration)
                systemTime = try fields.decodeIfPresent(Tolerant<TimeFields>.self, forKey: .systemTime)
                me = try fields.decodeIfPresent(Tolerant<RoleFields>.self, forKey: .me)
            }
        }

        struct IdentityFields: Decodable {
            let name: Tolerant<String>?
            let comment: Tolerant<String>?
            let sysModel: Tolerant<String>?
        }

        struct RegistrationFields: Decodable {
            let type: Tolerant<String>?
            let state: Tolerant<String>?
            let expiration: Tolerant<String>?
            let updateExpiration: Tolerant<String>?
        }

        struct TimeFields: Decodable {
            let timeZone: Tolerant<String>?
            let useNtp: Tolerant<Bool>?
        }

        struct RoleFields: Decodable {
            let roles: Tolerant<[Tolerant<String>]>?
        }
    }
}
