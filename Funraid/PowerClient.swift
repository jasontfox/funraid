import Foundation

extension UnraidClient {
    func fetchPower(for profile: ServerProfile) async throws -> PowerReading {
        let response = try await featureResponse(
            PowerResponse.self, for: profile,
            query: "query FunraidPower { upsDevices { id name status battery { chargeLevel estimatedRuntime } } }",
            permission: PowerReadError.permissionRequired, unavailable: PowerReadError.unavailable
        )
        return try response.envelope.reading(acceptsData: response.acceptsData)
    }

    private struct PowerResponse: Decodable {
        let data: Values?
        let errors: [GraphQLFailure]?

        func reading(acceptsData: Bool) throws -> PowerReading {
            let path: [GraphQLPath] = ["upsDevices"]
            let failures = errors?.filter { $0.affects(path) || $0.path?.starts(with: path) == true } ?? []
            if failures.contains(where: { $0.code == "UNAUTHENTICATED" }) { throw UnraidError.rejectedKey }
            if failures.contains(where: { $0.code == "FORBIDDEN" || $0.code == "UNAUTHORIZED" }) {
                throw PowerReadError.permissionRequired
            }

            guard acceptsData, let entries = available(data?.upsDevices?.value, at: path),
                  !entries.isEmpty || failures.isEmpty else {
                throw PowerReadError.unavailable
            }
            var isPartial = !failures.isEmpty
            var ids: Set<String> = []
            let devices = entries.enumerated().compactMap { index, entry -> PowerDevice? in
                let rowPath = path + [.index(index)]
                guard let row = entry.value,
                      let id = UnraidClient.nonEmpty(available(row.id?.value, at: rowPath + ["id"])),
                      let name = UnraidClient.nonEmpty(available(row.name?.value, at: rowPath + ["name"])),
                      id != "ups1" || name != "My UPS",
                      ids.insert(id).inserted else {
                    isPartial = true
                    return nil
                }

                let status = PowerStatus.parse(available(row.status?.value, at: rowPath + ["status"]))
                let batteryPath = rowPath + ["battery"]
                let showBattery = !status.contains(where: \.hidesBattery)
                let charge = available(row.battery?.value?.chargeLevel?.value, at: batteryPath + ["chargeLevel"])
                    .flatMap { (0...100).contains($0) ? $0 : nil }
                let runtime = available(row.battery?.value?.estimatedRuntime?.value, at: batteryPath + ["estimatedRuntime"])
                    .flatMap { $0 >= 0 ? $0 : nil }

                if status.isEmpty || !showBattery || charge == nil || runtime == nil { isPartial = true }
                return PowerDevice(id: id, name: name, status: status, chargePercent: showBattery ? charge : nil,
                                   runtimeSeconds: showBattery ? runtime : nil)
            }.sorted {
                let order = $0.name.localizedStandardCompare($1.name)
                return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
            }
            guard entries.isEmpty || !devices.isEmpty else { throw PowerReadError.unavailable }

            return PowerReading(devices: devices, isPartial: isPartial, fetchedAt: .now)
        }

        private func available<Value>(_ value: Value?, at path: [GraphQLPath]) -> Value? {
            GraphQLFailure.available(value, at: path, errors: errors)
        }

        struct Values: Decodable {
            let upsDevices: Tolerant<[Tolerant<Row>]>?
        }

        struct Row: Decodable {
            let id: Tolerant<String>?
            let name: Tolerant<String>?
            let status: Tolerant<String>?
            let battery: Tolerant<Battery>?
        }

        struct Battery: Decodable {
            let chargeLevel: Tolerant<Int>?
            let estimatedRuntime: Tolerant<Int>?
        }
    }
}
