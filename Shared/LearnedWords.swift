import Foundation

/// One word in his personal dictionary: how often he has used it, and the form
/// he typed (so a name keeps its capital letter when suggested back to him).
struct LearnedWordEntry: Codable, Equatable {
  var count: Int
  var form: String
}

/// His personal dictionary (1.25.0): the names and words no bundled list knows —
/// hospital staff names above all. A word he types that is in no dictionary is
/// counted each time he commits it; once it reaches the threshold it counts as
/// LEARNED: it gets suggested like any dictionary word and is never, ever
/// autocorrected away. Tapping his own word in the suggestion bar, or undoing
/// an autocorrection back to it, teaches it immediately.
///
/// Persisted in the App Group through SharedSettings, so it survives updates
/// and is shared between the app and the keyboard. Writes happen on word
/// commits (a few per sentence), never per keypress.
final class LearnedWords {

  /// Uses before a word counts as learned.
  static let learningThreshold = 3

  init(settings: SharedSettings = SharedSettings()) {
    self.settings = settings
    self.entries = settings.learnedWordEntries
  }

  func isLearned(_ word: String) -> Bool {
    (self.entries[Self.key(for: word)]?.count ?? 0) >= Self.learningThreshold
  }

  func count(for word: String) -> Int {
    self.entries[Self.key(for: word)]?.count ?? 0
  }

  /// One more committed use of a word that no dictionary knows.
  func recordUse(of word: String) {
    let key = Self.key(for: word)
    var entry = self.entries[key] ?? LearnedWordEntry(count: 0, form: word)
    entry.count += 1
    entry.form = word
    self.entries[key] = entry
    self.persist()
  }

  /// Teach a word right now, no counting: he explicitly kept it.
  func learnImmediately(_ word: String) {
    let key = Self.key(for: word)
    var entry = self.entries[key] ?? LearnedWordEntry(count: 0, form: word)
    entry.count = max(entry.count, Self.learningThreshold)
    entry.form = word
    self.entries[key] = entry
    self.persist()
  }

  /// Learned words starting with a prefix, most-used first — they outrank the
  /// bundled dictionary in the suggestion bar, because they are his words.
  func completions(forPrefix prefix: String, limit: Int = 3) -> [String] {
    let keyPrefix = Self.key(for: prefix)
    guard keyPrefix.count >= 1 else { return [] }
    return self.entries
      .filter { key, entry in
        entry.count >= Self.learningThreshold
          && key.hasPrefix(keyPrefix)
          && key != keyPrefix
      }
      .sorted { $0.value.count > $1.value.count }
      .prefix(limit)
      .map { $0.value.form }
  }

  /// Lookup key: case-insensitive for Latin (Arabic has no case to fold).
  private static func key(for word: String) -> String {
    word.lowercased()
  }

  private func persist() {
    self.settings.learnedWordEntries = self.entries
  }

  private let settings: SharedSettings
  private var entries: [String: LearnedWordEntry]
}
