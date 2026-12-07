import Foundation

extension UnraidClient {
    private static let logLineLimit = 25
    private static let logFileSizeLimit = 8 * 1024 * 1024
    private static let logResponseLimit = 256 * 1024
    private static let logLineByteLimit = 1024

    func fetchSystemLog(for profile: ServerProfile) async throws -> SystemLogReading {
        let inventoryPath: [GraphQLPath] = ["logFiles"]
        let inventory = try await featureResponse(
            SystemLogResponse.self, for: profile,
            query: "query FunraidSystemLogInventory { logFiles { name size } }",
            permission: SystemLogReadError.permissionRequired, unavailable: SystemLogReadError.unavailable,
            maxResponseBytes: Self.logResponseLimit
        )
        let response = inventory.envelope
        try response.checkAuthorization(at: inventoryPath)
        guard inventory.acceptsData,
              let files = response.available(response.data?.logFiles?.value, at: inventoryPath) else {
            throw SystemLogReadError.unavailable
        }

        var selectedSize: Int?
        for (index, entry) in files.enumerated() {
            let path = inventoryPath + [.index(index)]
            guard let name = response.available(entry.value?.name?.value, at: path + ["name"]),
                  Self.nonEmpty(name) != nil else {
                throw SystemLogReadError.unavailable
            }
            if name != "syslog" { continue }
            guard selectedSize == nil,
                  let size = response.available(entry.value?.size?.value, at: path + ["size"]),
                  size >= 0 else {
                throw SystemLogReadError.unavailable
            }
            selectedSize = size
        }

        guard let selectedSize else { return SystemLogReading(content: .unreported, fetchedAt: .now) }
        guard selectedSize <= Self.logFileSizeLimit else { throw SystemLogReadError.oversized }
        try Task.checkCancellation()

        let page = try await featureResponse(
            SystemLogResponse.self, for: profile,
            query: "query FunraidSystemLog { logFile(path: \"syslog\", lines: \(Self.logLineLimit)) { content } }",
            permission: SystemLogReadError.permissionRequired, unavailable: SystemLogReadError.unavailable,
            maxResponseBytes: Self.logResponseLimit
        )
        let pagePath: [GraphQLPath] = ["logFile"]
        try page.envelope.checkAuthorization(at: pagePath)
        guard page.acceptsData,
              let content = page.envelope.available(page.envelope.data?.logFile?.value?.content?.value,
                                                    at: pagePath + ["content"]) else {
            throw SystemLogReadError.unavailable
        }
        return SystemLogReading(content: Self.logExcerpt(content), fetchedAt: .now)
    }

    private static func logExcerpt(_ content: String) -> SystemLogReading.Content {
        guard !content.isEmpty else { return .lines([], shortened: false) }
        var parts = content.utf8.split(separator: 10, omittingEmptySubsequences: false)
        if content.utf8.last == 10 { parts.removeLast() }
        let excerpt = parts.suffix(logLineLimit)
        let shortened = excerpt.count < parts.count || excerpt.contains { $0.count > logLineByteLimit }
        let lines = excerpt.map { part in
            let line = String(decoding: part.prefix(logLineByteLimit), as: UTF8.self)
            let scalars = line.unicodeScalars.map { scalar in
                let code = scalar.value
                return (code < 32 && code != 9) || (127...159).contains(code) ? Unicode.Scalar(0xFFFD)! : scalar
            }
            return String(String.UnicodeScalarView(scalars))
        }
        return .lines(lines, shortened: shortened)
    }

    private struct SystemLogResponse: Decodable {
        let data: Values?
        let errors: [GraphQLFailure]?

        func checkAuthorization(at path: [GraphQLPath]) throws {
            let relevant = errors?.filter { $0.affects(path) || $0.path?.starts(with: path) == true } ?? []
            if relevant.contains(where: { $0.code == "UNAUTHENTICATED" }) { throw UnraidError.rejectedKey }
            if relevant.contains(where: { $0.code == "FORBIDDEN" || $0.code == "UNAUTHORIZED" }) {
                throw SystemLogReadError.permissionRequired
            }
        }

        func available<Value>(_ value: Value?, at path: [GraphQLPath]) -> Value? {
            GraphQLFailure.available(value, at: path, errors: errors)
        }

        struct Values: Decodable {
            let logFiles: Tolerant<[Tolerant<LogFile>]>?
            let logFile: Tolerant<LogContent>?
        }

        struct LogFile: Decodable {
            let name: Tolerant<String>?
            let size: Tolerant<Int>?
        }

        struct LogContent: Decodable {
            let content: Tolerant<String>?
        }
    }
}
