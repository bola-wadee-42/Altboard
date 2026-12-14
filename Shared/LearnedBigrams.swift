import Foundation

/// His own next-word habits (1.28.0, feature harvest — lean version of
/// QırımKey's n-gram suggestions): pairs of words he actually typed one
/// after another, so after a space the bar can offer the word he
/// usually says next. No model, no bundled data — only his pairs,
/// learned from typing commits, capped hard so the store can never
/// grow into the extension's memory budget (1.26.0 lessons).
///
/// Persisted in the App Group through SharedSettings. Writes happen on
/// word commits (a few per sentence), never per keypress.
final class LearnedBigrams {

  init(settings: SharedSettings = SharedSettings()) {
    self.settings = settings
    self.entries = settings.learnedBigramEntries
  }

  /// One more observed pair. Both words must be real words (letters,
  /// at least two characters) — numbers and one-letter fragments teach
  /// nothing worth suggesting.
  func record(previous: String, next: String) {
    guard Self.isLearnable(previous), Self.isLearnable(next) else { return }
    let key = previous.lowercased()
    var followers = self.entries[key] ?? [:]
    let form = next
    followers[form, default: 0] += 1
    // Keep only the strongest few followers per word.
    if followers.count > Self.maximumFollowers {
      let kept = followers.sorted { $0.value > $1.value }.prefix(Self.maximumFollowers)
      followers = Dictionary(uniqueKeysWithValues: kept.map { ($0.key, $0.value) })
    }
    self.entries[key] = followers
    self.persist()
  }

  /// The words he most often types after `word`, strongest first. A
  /// pair seen only once is not a habit yet and is not offered.
  func predictions(after word: String, limit: Int = 3) -> [String] {
    guard let followers = self.entries[word.lowercased()] else { return [] }
    return followers
      .filter { $0.value >= Self.minimumObservations }
      .sorted { $0.value > $1.value }
      .prefix(limit)
      .map { $0.key }
  }

  private static func isLearnable(_ word: String) -> Bool {
    word.count >= 2 && word.allSatisfy { $0.isLetter }
  }

  private func persist() {
    if self.entries.count > Self.maximumHeads {
      // Drop the weakest heads (lowest total observations) first.
      let excess = self.entries.count - Self.maximumHeads
      let droppable = self.entries
        .sorted { $0.value.values.reduce(0, +) < $1.value.values.reduce(0, +) }
        .prefix(excess)
      for (key, _) in droppable {
        self.entries.removeValue(forKey: key)
      }
    }
    self.settings.learnedBigramEntries = self.entries
  }

  private static let minimumObservations = 2
  private static let maximumHeads = 500
  private static let maximumFollowers = 8

  private let settings: SharedSettings
  private var entries: [String: [String: Int]]
}
