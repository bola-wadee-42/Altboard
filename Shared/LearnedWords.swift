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

  /// Bumped on every write, so caches keyed on learned words (the
  /// suggestion engine's memo) can tell their answers went stale.
  private(set) var version = 0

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
    self.version += 1
    self.pruneIfNeeded()
    self.settings.learnedWordEntries = self.entries
  }

  /// Stability guard (1.26.0): the store is re-encoded to UserDefaults on
  /// every word commit and scanned on every keystroke, so it must not grow
  /// without bound over months of typing. Past the cap, only unlearned
  /// counters (count below the learning threshold — words he has not
  /// actually taught it yet) are dropped, lowest first. A learned word is
  /// never pruned.
  private func pruneIfNeeded() {
    guard self.entries.count > Self.maximumEntries else { return }
    let excess = self.entries.count - Self.maximumEntries
    let droppable = self.entries
      .filter { $0.value.count < Self.learningThreshold }
      .sorted { $0.value.count < $1.value.count }
      .prefix(excess)
    for (key, _) in droppable {
      self.entries.removeValue(forKey: key)
    }
  }

  private static let maximumEntries = 6000

  private let settings: SharedSettings
  private var entries: [String: LearnedWordEntry]
}
