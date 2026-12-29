import Foundation
import Security

// What the app and its widgets share. The app puts the widgets' pictures there, the widgets only read them.
// It is a shared folder. Some installs don't get one (Sideloadly with a free Apple ID): there it is the keychain, which apps signed by the same person can share.
enum WidgetStore {
    static let kinds = ["stats", "date", "streak", "plans"]
    static let sizes = ["s", "m", "l", "c", "r"]   // small, medium, large, Lock Screen circle, Lock Screen rectangle

    struct Picture: Codable {
        let size: String
        let from: Double      // seconds since 1970; 0 is "from now on"
        let file: String      // empty: too old, the app has to be opened again
    }

    private static let folder: URL? = {
        #if P3NOGROUP
        return nil
        #else
        for group in groups() {
            if let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) {
                let dir = url.appendingPathComponent("widgets", isDirectory: true)
                try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                return dir
            }
        }
        return nil
        #endif
    }()

    // Sideloadly, AltStore and SideStore sign the app again and rename the group, so the real name is read from what they signed.
    // A widget can be signed with the app's own profile, so the app around it is asked too.
    private static let bundles: [Bundle] = {
        let own = Bundle.main.bundleURL
        guard own.pathExtension == "appex", let app = Bundle(url: own.deletingLastPathComponent().deletingLastPathComponent()) else { return [Bundle.main] }
        return [Bundle.main, app]
    }()

    private static let rights: [[String: Any]] = bundles.compactMap { bundle in
        guard let data = try? Data(contentsOf: bundle.bundleURL.appendingPathComponent("embedded.mobileprovision")),
              let start = data.range(of: Data("<?xml".utf8)), let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex),
              let plist = try? PropertyListSerialization.propertyList(from: data[start.lowerBound..<end.upperBound], format: nil) as? [String: Any] else { return nil }
        return plist["Entitlements"] as? [String: Any]
    }

    private static func groups() -> [String] {
        let found = bundles.flatMap { $0.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] ?? [] }
            + rights.flatMap { $0["com.apple.security.application-groups"] as? [String] ?? [] }
        return found.filter { $0.contains("app.p3rl.ios") } + found + ["group.app.p3rl.ios"]
    }

    // The keychain: a profile allows every name of its team, written as "TEAM.*". nil is the name the app gets by itself.
    private static let chains: [String?] = {
        let teams = rights.flatMap { $0["keychain-access-groups"] as? [String] ?? [] }.filter { $0.hasSuffix(".*") }
        return teams + teams.map { String($0.dropLast()) + "app.p3rl.shared" } + [nil]
    }()
    private(set) static var chainStatus: OSStatus = 0

    private static func item(_ name: String?) -> [CFString: Any] {
        var query: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: "app.p3rl.widgets"]
        if let name = name { query[kSecAttrAccount] = name }
        return query
    }

    private static func write(_ name: String, _ data: Data) -> Bool {
        if let folder = folder { return (try? data.write(to: folder.appendingPathComponent(name), options: .atomic)) != nil }
        SecItemDelete(item(name) as CFDictionary)
        for chain in chains {
            var query = item(name)
            query[kSecValueData] = data
            query[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            if let chain = chain { query[kSecAttrAccessGroup] = chain }
            chainStatus = SecItemAdd(query as CFDictionary, nil)
            if chainStatus == errSecSuccess { return true }
        }
        return false
    }

    static func read(_ name: String) -> Data? {
        if let folder = folder { return try? Data(contentsOf: folder.appendingPathComponent(name)) }
        var query = item(name), found: CFTypeRef?
        query[kSecReturnData] = true
        chainStatus = SecItemCopyMatching(query as CFDictionary, &found)
        return found as? Data
    }

    // The widgets without pictures: after a first install, or when the shared place has changed. The page has to send those again.
    static func missing() -> [String] {
        if folder != nil { SecItemDelete(item(nil) as CFDictionary) }
        return kinds.filter { read($0 + ".json") == nil }
    }

    #if P3TEST
    static var about: String {
        let sent = kinds.map { kind -> String in
            let size: Int = read(kind + ".json")?.count ?? 0
            return "\(kind) \(size)"
        }
        let names = chains.map { chain -> String in chain ?? "own" }
        let lines: [String] = [
            "folder \(folder == nil ? "no" : "yes"), key \(chainStatus), profiles \(rights.count) of \(bundles.count)",
            sent.joined(separator: " "), groups().joined(separator: " "), names.joined(separator: " ")
        ]
        return lines.joined(separator: "\n")
    }
    #endif

    private static var coming: [String: [Picture]] = [:]

    // One picture. Returns the widget's name when its last picture has arrived.
    static func save(_ body: [String: Any]) -> String? {
        guard let kind = body["k"] as? String, kinds.contains(kind), let size = body["z"] as? String, sizes.contains(size),
              let n = (body["a"] as? NSNumber)?.intValue, let all = (body["all"] as? NSNumber)?.intValue, (1...200).contains(all), (0..<all).contains(n),
              let from = (body["t"] as? NSNumber)?.doubleValue, let base64 = body["b"] as? String, base64.count < 4_000_000 else { return nil }
        if n == 0 { coming[kind] = [] }
        guard var list = coming[kind], list.count == n else { return nil }
        var file = ""
        // The keychain is not made for much data: only the next days go there.
        if !base64.isEmpty, folder != nil || from / 1000 < Date().timeIntervalSince1970 + 5 * 86400 {
            guard let data = Data(base64Encoded: base64) else { return nil }
            file = "\(kind)_\(n)"
            guard write(file, data) else { return nil }
        }
        list.append(Picture(size: size, from: from / 1000, file: file))
        coming[kind] = list
        guard n == all - 1, let index = try? JSONEncoder().encode(list), write(kind + ".json", index) else { return nil }
        coming[kind] = nil
        return kind
    }

    static func pictures(_ kind: String, _ size: String) -> [Picture] {
        guard let data = read(kind + ".json"),
              let list = try? JSONDecoder().decode([Picture].self, from: data) else { return [] }
        return list.filter { $0.size == size }.sorted { $0.from < $1.from }
    }
}
