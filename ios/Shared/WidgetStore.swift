import Foundation

struct WidgetRelease: Codable, Identifiable {
    let id: String
    let title: String
    let subtitle: String
    let date: Date
    let exact: Bool
    let link: String
}

struct WidgetSnapshot: Codable {
    let updatedAt: Date
    let releases: [WidgetRelease]
    var language: String? = nil
}

enum WidgetStore {
    static let group = "group.net.aerya.scrobr"
    static let filename = "calendar-widget.json"
    static var languagePreference: String {
        UserDefaults.standard.string(forKey: "flutter.scrobr_language") ?? "system"
    }
    static func resolvedLanguage(_ preference: String) -> String {
        let language = preference == "system" ? (Locale.preferredLanguages.first ?? "en") : preference
        return language.hasPrefix("fr") ? "fr" : "en"
    }
    static func text(_ english: String, _ french: String, preference: String? = nil) -> String {
        resolvedLanguage(preference ?? languagePreference) == "fr" ? french : english
    }


    static func groupCandidates(info: [String: Any], profile: [String: Any]?) -> [String] {
        var candidates = [String]()
        if let remapped = info["ALTAppGroups"] as? [String] { candidates += remapped }
        if let remapped = info["ALTAppGroups"] as? [String: String] { candidates += remapped.values }
        if let remapped = info["ALTAppGroups"] as? String { candidates.append(remapped) }
        if let entitlements = profile?["Entitlements"] as? [String: Any],
           let groups = entitlements["com.apple.security.application-groups"] as? [String] {
            candidates += groups
        }
        candidates.append(group)
        var seen = Set<String>()
        return candidates.filter { ($0 == group || $0.hasPrefix(group + ".")) && seen.insert($0).inserted }
    }

    private static func profile() -> [String: Any]? {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url),
              let start = data.range(of: Data("<plist".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex),
              let plist = try? PropertyListSerialization.propertyList(from: data[start.lowerBound..<end.upperBound], options: [], format: nil)
        else { return nil }
        return plist as? [String: Any]
    }

    static func fileURL() -> URL? {
        for candidate in groupCandidates(info: Bundle.main.infoDictionary ?? [:], profile: profile()) {
            if let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: candidate) {
                return container.appendingPathComponent(filename)
            }
        }
        return nil
    }

    @discardableResult static func write(_ releases: [WidgetRelease]) -> Bool {
        guard let url = fileURL(), let data = try? JSONEncoder().encode(WidgetSnapshot(updatedAt: Date(), releases: releases, language: languagePreference)) else { return false }
        do {
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            return true
        } catch { return false }
    }

    static func read() -> WidgetSnapshot? {
        guard let url = fileURL(), let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }
}
