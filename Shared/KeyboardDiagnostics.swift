import Foundation
import os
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
    lines.append("BolaBoard diagnostics")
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
    lines.append("freeMemory=\(os_proc_available_memory() / 1_000_000)MB footprint=\(ProcessFootprint.residentMB())MB")
    lines.append("modelFiles=\(Self.modelFiles(for: settings.selectedVariant))")
    lines.append("lastError=\(settings.lastDictationError ?? "none")")
    // In-keyboard dictation experiment (1.29.0): toggle, latches and
    // the keyboard's last resolved locale/rate line (M1). No
    // transcript text is ever recorded here.
    let latch = settings.inKeyboardLatchState
    lines.append(
      "inKeyboardDictation enabled=\(settings.inKeyboardDictationEnabled) "
        + "crashLatched=\(latch.crashLatched) captureFailedLatched=\(latch.captureFailedLatched) "
        + "attachMarker=\(latch.attachMarker) last=\(settings.inKeyboardDiagnostics ?? "none")"
    )
    lines.append("trace:")
    lines.append(DictationTrace.text())
    // The extension's own lifecycle/memory record (1.26.0): the footprint
    // line above measures this host app, never the keyboard process whose
    // jetsam limit decides whether typing survives.
    lines.append("kbTrace:")
    lines.append(KeyboardTrace.text())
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

  /// Names only, no contents: enough to tell a complete download from a half-extracted one.
  private static func modelFiles(for variant: ModelVariant) -> String {
    let root = FileManager.default
      .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("Models", isDirectory: true)
      .appendingPathComponent(variant.rawValue, isDirectory: true)
    guard
      let items = try? FileManager.default.contentsOfDirectory(atPath: root.path),
      !items.isEmpty
    else { return "none" }
    return items.sorted().prefix(20).joined(separator: ",")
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
