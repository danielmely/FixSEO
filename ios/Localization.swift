import Foundation

/// Looks up text in the language chosen in Account > Language (English, Spanish or French).
/// SwiftUI `Text("...")` translates itself through the environment; use `L(...)` for text built in code.
func L(_ key: String) -> String {
    let lang = UserDefaults.standard.string(forKey: "appLanguage") ?? "en"
    guard lang != "en",
          let path = Bundle.main.path(forResource: lang, ofType: "lproj"),
          let bundle = Bundle(path: path) else { return key }
    return bundle.localizedString(forKey: key, value: key, table: nil)
}
