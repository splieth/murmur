import Foundation
import Security

public enum AppGroup {
    /// The app's bundle identifier, which every other identifier builds on.
    /// It comes from the BUNDLE_PREFIX build setting by way of Info.plist.
    public static let base = Bundle.main.object(forInfoDictionaryKey: "MurmurIdentifier") as? String ?? "murmur"
    public static let identifier = "group.\(base)"
    public static let cloudContainer = "iCloud.\(base)"

    /// Falls back to the app's own folder when the group is missing, which
    /// only happens in a build without the entitlement.
    public static var container: URL {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier)
            ?? .applicationSupportDirectory
    }

    public static var defaults: UserDefaults {
        UserDefaults(suiteName: identifier) ?? .standard
    }

    public static var queue: JobQueue {
        JobQueue(root: container.appending(path: "Queue", directoryHint: .isDirectory))
    }

    /// The Murmur folder in iCloud Drive, or nil when iCloud is off. The
    /// first call can take a moment, so keep it off the main thread.
    public static func transcriptStore() -> TranscriptStore? {
        if let cloud = FileManager.default.url(forUbiquityContainerIdentifier: cloudContainer) {
            return TranscriptStore(directory: cloud.appending(path: "Documents", directoryHint: .isDirectory))
        }
        #if targetEnvironment(simulator)
        return TranscriptStore(directory: container.appending(path: "Transcripts", directoryHint: .isDirectory))
        #else
        return nil
        #endif
    }
}

/// Server address, token and route, shared by the app and its extensions.
/// The token is kept in the keychain of the app group.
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

    /// Whether the sidecar should pass recordings on to OpenAI.
    public var viaOpenAI: Bool {
        get { AppGroup.defaults.bool(forKey: "server.openai") }
        nonmutating set { AppGroup.defaults.set(newValue, forKey: "server.openai") }
    }

    public var server: Server? {
        Server(address: address, token: token, viaOpenAI: viaOpenAI)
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
            kSecAttrService: "murmur",
            kSecAttrAccount: key,
            kSecAttrAccessGroup: AppGroup.identifier,
        ]
    }
}
