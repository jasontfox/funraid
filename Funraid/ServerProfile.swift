import Foundation

struct ServerProfile: Codable, Sendable {
    let origin: URL
    let apiKey: String

    init(address: String, apiKey: String) throws {
        origin = try Self.normalizedOrigin(address)
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, key.utf8.allSatisfy({ (33...126).contains($0) }) else {
            throw UnraidError.invalidKey
        }
        self.apiKey = key
    }

    static func normalizedOrigin(_ address: String) throws -> URL {
        let address = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var components = URLComponents(string: address),
              components.scheme?.lowercased() == "https",
              let host = components.host, !host.isEmpty,
              components.user == nil, components.password == nil,
              components.query == nil, components.fragment == nil,
              ["", "/"].contains(components.percentEncodedPath)
        else {
            throw UnraidError.invalidAddress
        }
        if let port = components.port {
            guard (1...65535).contains(port) else { throw UnraidError.invalidAddress }
            if port == 443 { components.port = nil }
        }
        components.scheme = "https"
        components.host = host.lowercased()
        components.path = ""
        guard let origin = components.url else { throw UnraidError.invalidAddress }
        return origin
    }

    var graphQLEndpoint: URL {
        origin.appendingPathComponent("graphql")
    }
}
