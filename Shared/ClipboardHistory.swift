import Foundation

/// The last few things the user copied, kept so the keyboard can paste them back without a trip
/// to another app. It only ever records what the user asked it to record, and it never leaves the
/// device: the list lives in the App Group's own defaults.
enum ClipboardHistory {

  static let maximumItems = 30
  static let maximumLength = 4000

  static func items(defaults: UserDefaults? = nil) -> [String] {
    (self.store(defaults).stringArray(forKey: self.storageKey) ?? [])
  }

  static func record(_ text: String, defaults: UserDefaults? = nil) {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, trimmed.count <= Self.maximumLength else { return }

    var list = self.items(defaults: defaults)
    list.removeAll { $0 == trimmed }
    list.insert(trimmed, at: 0)
    if list.count > Self.maximumItems {
      list = Array(list.prefix(Self.maximumItems))
    }
    self.store(defaults).set(list, forKey: self.storageKey)
  }

  static func clear(defaults: UserDefaults? = nil) {
    self.store(defaults).removeObject(forKey: self.storageKey)
  }

  private static let storageKey = "clipboardHistory"

  private static func store(_ defaults: UserDefaults?) -> UserDefaults {
    defaults ?? AppGroup.sharedDefaults ?? .standard
  }
}
