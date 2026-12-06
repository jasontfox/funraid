import Foundation
import Security

struct ServerProfileStore {
    private var item: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Bundle.main.bundleIdentifier ?? "io.github.jasontfox.funraid",
            kSecAttrAccount as String: "saved-server",
            kSecAttrSynchronizable as String: false
        ]
    }

    func load() throws -> ServerProfile? {
        var query = item
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess,
              let data = result as? Data,
              let saved = try? JSONDecoder().decode(ServerProfile.self, from: data),
              let profile = try? ServerProfile(address: saved.origin.absoluteString, apiKey: saved.apiKey)
        else {
            throw ProfileStoreError.read
        }
        return profile
    }

    func save(_ profile: ServerProfile) throws {
        let data = try JSONEncoder().encode(profile)
        let values = [kSecValueData as String: data]
        let status = SecItemUpdate(item as CFDictionary, values as CFDictionary)
        if status == errSecSuccess { return }
        guard status == errSecItemNotFound else { throw ProfileStoreError.write }

        var entry = item
        entry[kSecValueData as String] = data
        entry[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        guard SecItemAdd(entry as CFDictionary, nil) == errSecSuccess else {
            throw ProfileStoreError.write
        }
    }

    func remove() throws {
        let status = SecItemDelete(item as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw ProfileStoreError.remove }
    }
}

enum ProfileStoreError: LocalizedError {
    case read, write, remove

    var errorDescription: String? {
        switch self {
        case .read: "Funraid couldn’t load the saved connection from Keychain."
        case .write: "Funraid couldn’t save the connection to Keychain. Try connecting again."
        case .remove: "Funraid couldn’t remove the saved connection from Keychain."
        }
    }
}
