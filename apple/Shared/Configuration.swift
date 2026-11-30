import Foundation
import CryptoKit
import Security
import LocalAuthentication

enum SharedConfiguration {
    static var group: String {
        guard let value = Bundle.main.object(forInfoDictionaryKey: "AirkeepAppGroup") as? String,
              !value.isEmpty, !value.contains("$(") else { return "group.io.airkeep" }
        return value
    }
    static var defaults: UserDefaults { UserDefaults(suiteName: group) ?? .standard }
    static let hostedEndpoint = "https://dashboard.airkeep.io"
    static var endpoint: String {
        get { defaults.string(forKey: "relayURL") ?? hostedEndpoint }
        set { defaults.set(newValue, forKey: "relayURL") }
    }
    static func clearSavedConnection() {
        defaults.removeObject(forKey: "relayURL")
        defaults.removeObject(forKey: "deviceID")
    }
    // Credential identity separates accounts that sign in at the same relay origin.
    static func accountKey(endpoint: String, token: String = TokenStore.read()) -> String {
        SHA256.hash(data: Data("\(endpoint)\n\(token)".utf8)).map { String(format: "%02x", $0) }.joined()
    }
    static var amsID: String {
        get { defaults.string(forKey: "amsID.\(accountKey(endpoint: endpoint))") ?? "0" }
        set { defaults.set(newValue, forKey: "amsID.\(accountKey(endpoint: endpoint))") }
    }
    static var environment: String {
        #if DEBUG
        "sandbox"
        #else
        "production"
        #endif
    }
    static var deviceID: String {
        get {
            if let id = defaults.string(forKey: "deviceID") { return id }
            let id = UUID().uuidString
            defaults.set(id, forKey: "deviceID")
            return id
        }
        set { defaults.set(newValue, forKey: "deviceID") }
    }
    static func cachedRules(endpoint: String) -> AlertRulesCache? {
        guard let data = defaults.data(forKey: "alertRules.\(accountKey(endpoint: endpoint))") else { return nil }
        return try? JSONDecoder().decode(AlertRulesCache.self, from: data)
    }
    static func cacheRules(_ cache: AlertRulesCache, endpoint: String) {
        if let data = try? JSONEncoder().encode(cache) { defaults.set(data, forKey: "alertRules.\(accountKey(endpoint: endpoint))") }
    }
    static func receiveAlertsIntent(endpoint: String) -> Bool? {
        defaults.object(forKey: "receiveAlerts.\(accountKey(endpoint: endpoint))") as? Bool
    }
    static func saveReceiveAlertsIntent(_ enabled: Bool, endpoint: String) {
        defaults.set(enabled, forKey: "receiveAlerts.\(accountKey(endpoint: endpoint))")
    }
    static func clearAccountData(endpoint: String, token: String = TokenStore.read()) {
        let key = accountKey(endpoint: endpoint, token: token)
        defaults.removeObject(forKey: "cachedReading.\(key)")
        defaults.removeObject(forKey: "amsID.\(key)")
        // Remove unscoped data from releases predating account isolation.
        defaults.removeObject(forKey: "cachedReading")
        defaults.removeObject(forKey: "amsID")
        defaults.removeObject(forKey: "alertRules.\(endpoint)")
        defaults.removeObject(forKey: "receiveAlerts.\(endpoint)")
        defaults.removeObject(forKey: "alertRules.\(key)")
        defaults.removeObject(forKey: "receiveAlerts.\(key)")
    }
    static var cached: Reading? {
        get {
            guard let data = defaults.data(forKey: "cachedReading.\(accountKey(endpoint: endpoint))") else { return nil }
            return try? JSONDecoder().decode(Reading.self, from: data)
        }
        set { cacheReading(newValue, endpoint: endpoint, token: TokenStore.read()) }
    }
    static func cacheReading(_ reading: Reading?, endpoint: String, token: String) {
        let key = "cachedReading.\(accountKey(endpoint: endpoint, token: token))"
        defaults.set(try? JSONEncoder().encode(reading), forKey: key)
    }
}

enum TokenStore {
    private static func query(account: String) -> [String: Any] {
        var query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                   kSecAttrService as String: "Airkeep relay",
                                   kSecAttrAccount as String: account]
        #if os(macOS)
        // Use the data-protection Keychain so signed access groups control sharing.
        // The login Keychain's per-binary ACLs repeatedly prompted after rebuilds.
        query[kSecUseDataProtectionKeychain as String] = true
        #endif
        // Signing expands the team prefix in Info.plist.
        if let group = Bundle.main.object(forInfoDictionaryKey: "AirkeepKeychainGroup") as? String,
           !group.contains("$("), !group.isEmpty {
            query[kSecAttrAccessGroup as String] = group
        }
        return query
    }
    static func read(account: String = "bearer-token") -> String {
        var query = query(account: account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        // A background read must not open an authentication prompt.
        let context = LAContext()
        context.interactionNotAllowed = true
        query[kSecUseAuthenticationContext as String] = context
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }
    static func save(_ value: String, account: String = "bearer-token") throws {
        let data = Data(value.utf8)
        var query = query(account: account)
        let update = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if update == errSecSuccess { return }
        guard update == errSecItemNotFound else { throw StorageError.keychain(update) }
        query[kSecValueData as String] = data
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let result = SecItemAdd(query as CFDictionary, nil)
        guard result == errSecSuccess else { throw StorageError.keychain(result) }
    }
    static func delete(account: String) throws {
        let status = SecItemDelete(query(account: account) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw StorageError.keychain(status) }
    }
    enum StorageError: LocalizedError {
        case keychain(OSStatus)
        var errorDescription: String? { "Could not save relay token to the shared Keychain. Check signing and app group capabilities." }
    }
}
