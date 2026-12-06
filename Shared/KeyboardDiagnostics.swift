import Foundation
import UIKit

/// Builds the one block of text we cannot get from outside the phone: whether iOS registered the
/// keyboard extension at all, and whether the shared container the app and keyboard talk through
/// is actually reachable on this install.
enum KeyboardDiagnostics {

  static func report() -> String {
    let bundle = Bundle.main
    let info = bundle.infoDictionary
    let version = info?["CFBundleShortVersionString"] as? String ?? "?"
    let build = info?["CFBundleVersion"] as? String ?? "?"
    let bundleID = bundle.bundleIdentifier ?? "?"

    var lines: [String] = []
    lines.append("Altboard diagnostics")
    lines.append("app=\(version) (\(build)) bundle=\(bundleID)")
    lines.append("ios=\(UIDevice.current.systemVersion) device=\(UIDevice.current.model)")
    lines.append("locale=\(Locale.preferredLanguages.prefix(3).joined(separator: ","))")

    let keyboards = UserDefaults.standard.stringArray(forKey: "AppleKeyboards") ?? []
    lines.append("keyboards=\(keyboards.joined(separator: ","))")
    lines.append("keyboardRegistered=\(keyboards.contains(where: matchesSayboardKeyboard))")
    lines.append("keyboardEnabled=\(keyboards.contains(where: isEnabledSayboardKeyboard))")

    let plugins = pluginBundles()
    lines.append("plugins=\(plugins.isEmpty ? "none" : plugins.joined(separator: " | "))")
    lines.append("appGroup \(AppGroup.diagnosticsSummary)")

    let settings = SharedSettings()
    lines.append("variant=\(settings.selectedVariant.rawValue) outcome=\(settings.lastDictationOutcome?.rawValue ?? "none")")
    return lines.joined(separator: "\n")
  }

  /// Same shape match the permission service uses: a sideloaded install carries a rewritten
  /// extension identifier, so the exact App Store identifier is not enough.
  private static func matchesSayboardKeyboard(_ identifier: String) -> Bool {
    let lower = identifier.lowercased()
    return lower.contains("sayboard") && lower.contains("keyboard")
  }

  /// Apple lists the keyboards that are turned on as <identifier>@<locale>, so an identifier we
  /// recognise means the user has already added us, not merely that iOS knows about us.
  private static func isEnabledSayboardKeyboard(_ identifier: String) -> Bool {
    self.matchesSayboardKeyboard(identifier)
  }

  private static func pluginBundles() -> [String] {
    guard
      let url = Bundle.main.builtInPlugInsURL,
      let items = try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)
    else { return [] }

    return items.map { item in
      let plugin = Bundle(url: item)
      let identifier = plugin?.bundleIdentifier ?? "?"
      let point = (plugin?.object(forInfoDictionaryKey: "NSExtension") as? [String: Any])?[
        "NSExtensionPointIdentifier"
      ] as? String
      return "\(item.lastPathComponent) id=\(identifier) point=\(point ?? "?")"
    }
  }
}
