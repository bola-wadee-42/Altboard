import Foundation

/// The emoji strip learns his order (1.28.0, feature harvest): the
/// emojis he actually taps move to the front, the built-in favourites
/// fill the rest. Pure functions over a small persisted list — the
/// strip was a fixed list before, identical for everyone forever.
enum RecentEmoji {

  static let maximumRecents = 20

  /// Record one use: most-recent-first, no duplicates, capped.
  static func recording(_ emoji: String, into recents: [String]) -> [String] {
    var result = recents.filter { $0 != emoji }
    result.insert(emoji, at: 0)
    return Array(result.prefix(Self.maximumRecents))
  }

  /// What the strip shows: his recents first, then the built-in
  /// favourites he has not already promoted, de-duplicated.
  static func stripOrder(recents: [String], defaults: [String]) -> [String] {
    var seen: Set<String> = []
    var result: [String] = []
    for emoji in recents + defaults where seen.insert(emoji).inserted {
      result.append(emoji)
    }
    return result
  }
}
