import Foundation

extension UnraidClient {
    func readNetworkInterfaces(for profile: ServerProfile) async throws -> NetworkServicesReading {
        try await readNetworkGroup(
            .interfaces, for: profile, path: "networkInterfaces",
            query: "query FunraidNetworkInterfaces { networkInterfaces { id name operstate } }"
        )
    }

    func readReportedServices(for profile: ServerProfile) async throws -> NetworkServicesReading {
        try await readNetworkGroup(
            .services, for: profile, path: "services",
            query: "query FunraidServices { services { id name online } }"
        )
    }

    private func readNetworkGroup(
        _ group: NetworkServiceGroup, for profile: ServerProfile, path: GraphQLPath, query: String
    ) async throws -> NetworkServicesReading {
        let permission = NetworkServicesReadError.permissionRequired(group)
        let unavailable = NetworkServicesReadError.unavailable(group)
        let result = try await featureResponse(NetworkServicesResponse.self, for: profile, query: query,
                                               permission: permission, unavailable: unavailable)
        return try result.envelope.reading(group: group, path: [path], acceptsData: result.acceptsData)
    }

    private struct NetworkServicesResponse: Decodable {
        let data: Values?
        let errors: [GraphQLFailure]?

        func reading(group: NetworkServiceGroup, path: [GraphQLPath], acceptsData: Bool) throws -> NetworkServicesReading {
            if errors?.contains(where: { $0.code == "UNAUTHENTICATED" }) == true {
                throw UnraidError.rejectedKey
            }
            if errors?.contains(where: {
                ($0.code == "FORBIDDEN" || $0.code == "UNAUTHORIZED")
                    && ($0.affects(path) || $0.path?.starts(with: path) == true)
            }) == true {
                throw NetworkServicesReadError.permissionRequired(group)
            }

            let rawRows = group == .interfaces ? data?.networkInterfaces : data?.services
            guard acceptsData, let entries = available(rawRows?.value, at: path) else {
                throw NetworkServicesReadError.unavailable(group)
            }
            var isPartial = errors?.contains { $0.path?.starts(with: path) == true } ?? false
            if entries.isEmpty, isPartial { throw NetworkServicesReadError.unavailable(group) }

            var ids: Set<String> = []
            let rows = entries.enumerated().compactMap { index, entry -> NetworkServiceRow? in
                let rowPath = path + [.index(index)]
                guard let row = entry.value,
                      let id = available(row.id?.value, at: rowPath + ["id"]), UnraidClient.nonEmpty(id) != nil,
                      let name = UnraidClient.nonEmpty(available(row.name?.value, at: rowPath + ["name"])),
                      ids.insert(id).inserted else {
                    isPartial = true
                    return nil
                }
                let mapped = displayValues(row: row, name: name, group: group, path: rowPath)
                if mapped.status == nil { isPartial = true }
                return NetworkServiceRow(id: id, name: mapped.name, status: mapped.status ?? .unknown)
            }.sorted {
                let order = $0.name.localizedStandardCompare($1.name)
                return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
            }
            guard entries.isEmpty || !rows.isEmpty else { throw NetworkServicesReadError.unavailable(group) }
            return NetworkServicesReading(rows: rows, isPartial: isPartial, fetchedAt: .now)
        }

        private func displayValues(
            row: Row, name: String, group: NetworkServiceGroup, path: [GraphQLPath]
        ) -> (name: String, status: NetworkServiceStatus?) {
            if group == .interfaces {
                return (name, NetworkServiceStatus(interfaceState: available(row.operstate?.value, at: path + ["operstate"])))
            }
            let online = available(row.online?.value, at: path + ["online"])
            if name == "dynamic-remote-access" {
                return ("Dynamic Remote Access", online.map { $0 ? .enabled : .disabled })
            }
            return (name == "unraid-api" ? "Unraid API" : name, online.map { $0 ? .online : .offline })
        }

        private func available<Value>(_ value: Value?, at path: [GraphQLPath]) -> Value? {
            GraphQLFailure.available(value, at: path, errors: errors)
        }

        struct Values: Decodable {
            let networkInterfaces: Tolerant<[Tolerant<Row>]>?
            let services: Tolerant<[Tolerant<Row>]>?
        }

        struct Row: Decodable {
            let id: Tolerant<String>?
            let name: Tolerant<String>?
            let operstate: Tolerant<String>?
            let online: Tolerant<Bool>?
        }
    }
}
