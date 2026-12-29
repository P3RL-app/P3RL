import Foundation

// The folder the app and its widgets share. The app puts the widgets' pictures there, the widgets only read them.
enum WidgetStore {
    static let kinds = ["stats", "date", "streak", "plans"]
    static let sizes = ["s", "m", "l", "c", "r"]   // small, medium, large, Lock Screen circle, Lock Screen rectangle

    struct Picture: Codable {
        let size: String
        let from: Double      // seconds since 1970; 0 is "from now on"
        let file: String      // empty: too old, the app has to be opened again
    }

    static let folder: URL? = {
        for group in groups() {
            if let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) {
                let dir = url.appendingPathComponent("widgets", isDirectory: true)
                try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                return dir
            }
        }
        return nil
    }()

    // Sideloadly, AltStore and SideStore sign the app again and rename the group, so the real name is read from what they signed.
    private static func groups() -> [String] {
        var found = Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] ?? []
        if let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"), let data = try? Data(contentsOf: url),
           let start = data.range(of: Data("<?xml".utf8)), let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex),
           let plist = try? PropertyListSerialization.propertyList(from: data[start.lowerBound..<end.upperBound], format: nil) as? [String: Any],
           let rights = plist["Entitlements"] as? [String: Any], let list = rights["com.apple.security.application-groups"] as? [String] {
            found += list
        }
        return found.filter { $0.contains("app.p3rl.ios") } + found + ["group.app.p3rl.ios"]
    }

    private static var coming: [String: [Picture]] = [:]

    // One picture. Returns the widget's name when its last picture has arrived.
    static func save(_ body: [String: Any]) -> String? {
        guard let folder = folder, let kind = body["k"] as? String, kinds.contains(kind), let size = body["z"] as? String, sizes.contains(size),
              let n = (body["a"] as? NSNumber)?.intValue, let all = (body["all"] as? NSNumber)?.intValue, (1...200).contains(all), (0..<all).contains(n),
              let from = (body["t"] as? NSNumber)?.doubleValue, let base64 = body["b"] as? String, base64.count < 4_000_000 else { return nil }
        if n == 0 { coming[kind] = [] }
        guard var list = coming[kind], list.count == n else { return nil }
        var file = ""
        if !base64.isEmpty {
            guard let data = Data(base64Encoded: base64) else { return nil }
            file = "\(kind)_\(n)"
            guard (try? data.write(to: folder.appendingPathComponent(file), options: .atomic)) != nil else { return nil }
        }
        list.append(Picture(size: size, from: from / 1000, file: file))
        coming[kind] = list
        guard n == all - 1, let index = try? JSONEncoder().encode(list),
              (try? index.write(to: folder.appendingPathComponent(kind + ".json"), options: .atomic)) != nil else { return nil }
        coming[kind] = nil
        return kind
    }

    static func pictures(_ kind: String, _ size: String) -> [Picture] {
        guard let folder = folder, let data = try? Data(contentsOf: folder.appendingPathComponent(kind + ".json")),
              let list = try? JSONDecoder().decode([Picture].self, from: data) else { return [] }
        return list.filter { $0.size == size }.sorted { $0.from < $1.from }
    }
}
