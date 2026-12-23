import Foundation

/// How macOS lets an app press shortcuts and move windows, in the words its System Settings uses.
/// It was a switch under Accessibility, until macOS 27 made it a list that apps are added to.
public enum AccessGuide {
    /// Whether apps are added to a list, instead of having a switch.
    public static let isList = words != nil

    public static let name = word("ACCESSIBILITY", or: "Accessibility")

    /// What to do once System Settings is open.
    public static let steps: [String] = {
        guard isList else { return ["Find Gesture in the list, and turn on its switch."] }
        return [
            "Click + under the list, and choose Gesture.",
            "Click “\(word("ACCESSIBILITY_ADD_BYPASS", or: "Override System Protections"))”, then OK on each row.",
            "Click “\(word("ACCESSIBILITY_BYPASS_ALLOW", or: "Allow"))”, and enter your password.",
        ]
    }()

    /// What the menu of the list's + button calls the apps that asked.
    public static let recentlyRequested = word("ACCESSIBILITY_ADD_MENU_RECENTLY_REQUESTED", or: "Recently Requested")

    private static func word(_ key: String, or usual: String) -> String { words?[key] ?? usual }

    /// System Settings' own texts, in the user's language. Nil where it still has the switch.
    private static let words: [String: String]? = {
        let file = "/System/Library/ExtensionKit/Extensions/SecurityPrivacyExtension.appex/Contents/Resources/Localizable.loctable"
        guard let data = FileManager.default.contents(atPath: file),
              let table = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else { return nil }
        let language = Bundle.preferredLocalizations(from: Array(table.keys), forPreferences: Locale.preferredLanguages).first ?? "en"
        let words = (table[language] as? [String: Any] ?? [:]).compactMapValues { $0 as? String }
        guard words["ACCESSIBILITY_ADD_BYPASS"] != nil else { return nil }
        return words
    }()
}
