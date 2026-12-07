import Foundation

extension UnraidClient {
    func fetchBootDevices(for profile: ServerProfile) async throws -> BootDevicesReading {
        let response = try await featureResponse(
            BootDevicesResponse.self, for: profile,
            query: "query FunraidBootDevices { array { bootDevices { idx type status fsType fsSize fsFree } } }",
            permission: BootDevicesReadError.permissionRequired, unavailable: BootDevicesReadError.unavailable
        )
        return try response.envelope.reading(acceptsData: response.acceptsData)
    }

    private struct BootDevicesResponse: Decodable {
        let data: Values?
        let errors: [GraphQLFailure]?

        func reading(acceptsData: Bool) throws -> BootDevicesReading {
            let arrayPath: [GraphQLPath] = ["array"]
            let listPath = arrayPath + ["bootDevices"]
            let relevant = errors?.filter { $0.affects(arrayPath) || $0.path?.starts(with: arrayPath) == true } ?? []
            if relevant.contains(where: { $0.code == "UNAUTHENTICATED" }) { throw UnraidError.rejectedKey }
            if relevant.contains(where: { $0.code == "FORBIDDEN" || $0.code == "UNAUTHORIZED" }) {
                throw BootDevicesReadError.permissionRequired
            }
            guard acceptsData, let devices = available(data?.array?.value?.bootDevices?.value, at: listPath) else {
                throw BootDevicesReadError.unavailable
            }
            var partial = relevant.contains { $0.path?.starts(with: listPath) == true }
            if devices.isEmpty, partial { throw BootDevicesReadError.unavailable }

            var indices: Set<Int> = []
            let rows = devices.enumerated().compactMap { index, entry -> BootDevice? in
                let path = listPath + [.index(index)]
                guard let row = entry.value, let id = available(row.idx?.value, at: path + ["idx"]),
                      id >= 0, indices.insert(id).inserted else {
                    partial = true
                    return nil
                }
                let kind = BootDevice.Kind(apiValue: available(row.type?.value, at: path + ["type"]))
                let status = UnraidClient.nonEmpty(available(row.status?.value, at: path + ["status"]))
                let filesystem = UnraidClient.nonEmpty(available(row.fsType?.value, at: path + ["fsType"]))
                let capacity = StorageCapacity(
                    totalKB: available(row.fsSize?.value, at: path + ["fsSize"]),
                    usedKB: nil,
                    freeKB: available(row.fsFree?.value, at: path + ["fsFree"])
                )
                if kind == .unknown || status == nil || filesystem == nil || capacity?.freeBytes == nil {
                    partial = true
                }
                return BootDevice(id: id, kind: kind, status: status, filesystem: filesystem, capacity: capacity)
            }.sorted { $0.id < $1.id }
            guard devices.isEmpty || !rows.isEmpty else { throw BootDevicesReadError.unavailable }
            return BootDevicesReading(rows: rows, isPartial: partial, fetchedAt: .now)
        }

        private func available<Value>(_ value: Value?, at path: [GraphQLPath]) -> Value? {
            GraphQLFailure.available(value, at: path, errors: errors)
        }

        struct Values: Decodable {
            let array: Tolerant<ArrayValues>?
        }

        struct ArrayValues: Decodable {
            let bootDevices: Tolerant<[Tolerant<Row>]>?
        }

        struct Row: Decodable {
            let idx: Tolerant<Int>?
            let type: Tolerant<String>?
            let status: Tolerant<String>?
            let fsType: Tolerant<String>?
            let fsSize: Tolerant<Int64>?
            let fsFree: Tolerant<Int64>?
        }
    }
}
