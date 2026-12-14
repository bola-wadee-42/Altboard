import Foundation

/// The user's own iOS supplementary lexicon (1.28.0, feature harvest —
/// idea from Lyklaborð): contact names and the Text Replacement
/// shortcuts he already set up system-wide, handed to the keyboard by
/// `requestSupplementaryLexicon` with no Full Access needed. Names are
/// suggested and never autocorrected away; a shortcut typed as a whole
/// word expands on space, exactly like a snippet.
///
/// Pure value type so the decisions are unit-testable; the view
/// controller fetches the system lexicon once per appearance and hands
/// the entries here. Bounded on purpose: a huge address book must not
/// grow the extension's memory (1.26.0 jetsam lessons).
struct SupplementaryLexicon: Equatable {

  struct Entry: Equatable {
    /// What he types (a shortcut, or a contact's name).
    let userInput: String
    /// What it stands for (the replacement phrase, or the name itself).
    let documentText: String
  }

  init(entries: [Entry]) {
    var expansions: [String: String] = [:]
    var words: [String] = []
    var seen: Set<String> = []
    for entry in entries.prefix(Self.maximumEntries) {
      let input = entry.userInput.trimmingCharacters(in: .whitespacesAndNewlines)
      let text = entry.documentText.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !input.isEmpty, !text.isEmpty else { continue }
      if input != text {
        expansions[input.lowercased()] = text
      }
      // Single words join the suggestion/known pool; multi-word phrases
      // are reachable through their shortcut expansion instead.
      for candidate in [input, text] where !candidate.contains(where: \.isWhitespace) {
        let key = candidate.lowercased()
        if seen.insert(key).inserted {
          words.append(candidate)
        }
      }
    }
    self.expansions = expansions
    self.words = words
    self.knownKeys = seen
  }

  static let empty = SupplementaryLexicon(entries: [])

  var isEmpty: Bool { self.words.isEmpty && self.expansions.isEmpty }

  /// A lexicon word is his — never autocorrect it away.
  func isKnown(_ word: String) -> Bool {
    self.knownKeys.contains(word.lowercased())
  }

  /// Lexicon words starting with the prefix, shortest first (names he
  /// is finishing, not long phrases).
  func completions(forPrefix prefix: String, limit: Int = 3) -> [String] {
    let keyPrefix = prefix.lowercased()
    guard keyPrefix.count >= 2 else { return [] }
    return self.words
      .filter { $0.lowercased().hasPrefix(keyPrefix) && $0.lowercased() != keyPrefix }
      .sorted { $0.count < $1.count }
      .prefix(limit)
      .map { $0 }
  }

  /// The phrase a typed shortcut stands for, if it is one.
  func expansion(forShortcut word: String) -> String? {
    self.expansions[word.lowercased()]
  }

  private static let maximumEntries = 2_000

  private let expansions: [String: String]
  private let words: [String]
  private let knownKeys: Set<String>
}
