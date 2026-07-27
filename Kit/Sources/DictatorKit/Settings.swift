import Foundation
import Security

public enum AppGroup {
    public static let identifier = "group.com.splieth.dictator"
    public static let cloudContainer = "iCloud.com.splieth.dictator"

    public static var container: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier)
    }

    public static var defaults: UserDefaults {
        UserDefaults(suiteName: identifier) ?? .standard
    }

    public static var queue: JobQueue? {
        container.map { JobQueue(root: $0.appending(path: "Queue", directoryHint: .isDirectory)) }
    }
}

/// Server address and token, shared by the app and its extensions. The
/// token is kept in the keychain of the app group.
public struct Settings: Sendable {
    public init() {}

    public var address: String {
        get { AppGroup.defaults.string(forKey: "server.address") ?? "" }
        nonmutating set { AppGroup.defaults.set(newValue, forKey: "server.address") }
    }

    public var token: String {
        get { Keychain.read("server.token") ?? "" }
        nonmutating set { Keychain.write(newValue, for: "server.token") }
    }

    public var server: Server? {
        Server(address: address, token: token)
    }
}

enum Keychain {
    static func read(_ key: String) -> String? {
        var query = base(key)
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data
        else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func write(_ value: String, for key: String) {
        SecItemDelete(base(key) as CFDictionary)
        guard !value.isEmpty else { return }
        var item = base(key)
        item[kSecValueData] = Data(value.utf8)
        // Background uploads run while the phone is locked.
        item[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(item as CFDictionary, nil)
    }

    private static func base(_ key: String) -> [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: "dictator",
            kSecAttrAccount: key,
            kSecAttrAccessGroup: AppGroup.identifier,
        ]
    }
}
