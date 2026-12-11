import Foundation

/// The bundled Arabic word list and its lookups — the dictionary half of the
/// typing suggestion engine.
///
/// Source: the Arabic 50k frequency list from FrequencyWords by Hermit Dave
/// (MIT License; the underlying data comes from OpenSubtitles 2018, which is
/// heavy on spoken and Egyptian Arabic — عايز، كده، دكتور are all in it).
/// Filtered to 44,006 pure-Arabic-letter words, bundled as `arabic-words.txt`
/// in frequency order (most frequent first).
///
/// Performance is a hard requirement (the keyboard must never feel heavier),
/// and so is memory (1.26.0): this lives in the keyboard extension, whose
/// jetsam limit on his 3 GB iPhone is the tightest budget in the app. The
/// 1.25.x storage kept the same 44k words four times over — a Set, a sorted
/// array, a rank dictionary and a normalised-form dictionary — roughly
/// 6–7 MB of heap for a 519 KB file. Storage is now one sorted array plus
/// two flat parallel arrays (frequency ranks, and a sorted normalised-key
/// index), about 1.2 MB, and every lookup is a binary search over those.
/// Membership used to be a Set hit; it is now ~16 short string compares,
/// which the correction generator (a few dozen variants per call) does not
/// feel. Behaviour — membership, completion order, correction order — is
/// identical, pinned by the same unit tests.
final class WordDictionary: @unchecked Sendable {

  /// The one Arabic dictionary the app and keyboard share.
  static let arabic = WordDictionary()

  init() {}

  /// Builds a dictionary from words in frequency order (most frequent first).
  /// Used for the bundled list and directly by tests.
  init(wordsInFrequencyOrder words: [String]) {
    self.storage = Storage(wordsInFrequencyOrder: words)
    self.isLoaded = true
  }

  private(set) var isLoaded = false

  /// Loads the bundled list once, on a background queue. Suggestions simply
  /// return nothing until this finishes (a fraction of a second).
  func loadBundledIfNeeded() {
    self.lock.lock()
    if self.isLoaded || self.isLoading {
      self.lock.unlock()
      return
    }
    self.isLoading = true
    self.lock.unlock()
    DispatchQueue.global(qos: .userInitiated).async {
      let words = Self.readBundledWords()
      let storage = Storage(wordsInFrequencyOrder: words)
      self.lock.lock()
      self.storage = storage
      self.isLoaded = true
      self.isLoading = false
      self.lock.unlock()
    }
  }

  // MARK: - Lookups

  /// Exact membership: the word as written is a dictionary word.
  func contains(_ word: String) -> Bool {
    guard self.isLoaded else { return false }
    return self.snapshot.contains(word)
  }

  /// Completions for a partial word, most frequent first.
  func completions(forPrefix prefix: String, limit: Int = 6) -> [String] {
    guard prefix.count >= 2, self.isLoaded else { return [] }
    return self.snapshot.completions(forPrefix: prefix, limit: limit)
  }

  /// Correction candidates for a word that is NOT in the dictionary, best
  /// first: smallest edit distance, then most frequent. Generated from the
  /// classic cheap variant families — one deletion, one adjacent
  /// transposition, the common Arabic letter confusions (ة/ه، ى/ي، hamza
  /// forms) — plus anything whose normalised form matches, so a word typed
  /// without its hamza still finds its dictionary spelling.
  func corrections(for word: String) -> [String] {
    guard self.isLoaded else { return [] }
    return self.snapshot.corrections(for: word)
  }

  // MARK: - Normalisation

  /// Folds the letter forms Arabic typists mix up, for candidate matching
  /// only — never for rewriting what he typed: hamza carriers to their base
  /// letters, ى to ي, and diacritics/tatweel dropped.
  static func normalize(_ word: String) -> String {
    var scalars = String.UnicodeScalarView()
    for scalar in word.unicodeScalars {
      switch scalar.value {
      case 0x0622, 0x0623, 0x0625, 0x0671: // آ أ إ ٱ
        scalars.append("\u{0627}") // ا
      case 0x0624: // ؤ
        scalars.append("\u{0648}") // و
      case 0x0626, 0x0649: // ئ ى
        scalars.append("\u{064A}") // ي
      case 0x0629: // ة
        scalars.append("\u{0647}") // ه
      case 0x0640: // tatweel
        continue
      default:
        if scalar.properties.generalCategory != .nonspacingMark {
          scalars.append(scalar)
        }
      }
    }
    return String(scalars)
  }

  fileprivate static func confusionVariants(of character: Character) -> [Character] {
    switch character {
    case "ة": return ["ه"]
    case "ه": return ["ة"]
    case "ى": return ["ي"]
    case "ي": return ["ى"]
    case "ا": return ["أ", "إ", "آ"]
    case "أ", "إ", "آ": return ["ا"]
    default: return []
    }
  }

  /// Plain Levenshtein over characters; the words involved are short.
  static func editDistance(_ lhs: String, _ rhs: String) -> Int {
    let left = Array(lhs)
    let right = Array(rhs)
    if left.isEmpty { return right.count }
    if right.isEmpty { return left.count }
    var previous = Array(0...right.count)
    var current = [Int](repeating: 0, count: right.count + 1)
    for i in 1...left.count {
      current[0] = i
      for j in 1...right.count {
        let cost = left[i - 1] == right[j - 1] ? 0 : 1
        current[j] = min(
          previous[j] + 1,
          current[j - 1] + 1,
          previous[j - 1] + cost,
        )
      }
      swap(&previous, &current)
    }
    return previous[right.count]
  }

  // MARK: - Storage

  /// One immutable snapshot of the list. Readers grab it under the lock and
  /// then work lock-free; the background load swaps it in whole, so a lookup
  /// can never observe a half-built index (the 1.25.x code mutated four
  /// collections in place while the main thread could already be reading).
  private struct Storage {

    /// Every word, sorted. The only place word strings are stored.
    let sortedWords: [String]
    /// Frequency rank (0 = most frequent), parallel to `sortedWords`.
    let ranks: [UInt32]
    /// Normalised forms that differ from their word, sorted — 14,490 of the
    /// 44,006 bundled words. Parallel to `normalizedWordIndices`.
    let normalizedKeys: [String]
    /// Index into `sortedWords` for each entry in `normalizedKeys`.
    let normalizedWordIndices: [UInt32]

    init(wordsInFrequencyOrder words: [String]) {
      // Stable sort: among duplicate spellings the earliest (most frequent)
      // occurrence stays first, matching the old rank dictionary's
      // first-wins rule. The bundled list has no duplicates.
      let pairs = words.enumerated()
        .map { (word: $1, rank: UInt32($0)) }
        .sorted { $0.word < $1.word }
      self.sortedWords = pairs.map(\.word)
      self.ranks = pairs.map(\.rank)

      var normalized: [(key: String, index: UInt32)] = []
      normalized.reserveCapacity(words.count / 3)
      for (index, pair) in pairs.enumerated() {
        let key = WordDictionary.normalize(pair.word)
        if key != pair.word {
          normalized.append((key: key, index: UInt32(index)))
        }
      }
      normalized.sort { $0.key < $1.key }
      self.normalizedKeys = normalized.map(\.key)
      self.normalizedWordIndices = normalized.map(\.index)
    }

    /// First index whose word is >= `target` (the whole list is one
    /// contiguous run per prefix from there).
    private func lowerBound(of target: String) -> Int {
      var low = 0
      var high = self.sortedWords.count
      while low < high {
        let mid = (low + high) / 2
        if self.sortedWords[mid] < target {
          low = mid + 1
        } else {
          high = mid
        }
      }
      return low
    }

    /// Index of the word, or nil. Duplicates resolve to the first (most
    /// frequent) occurrence.
    private func index(of word: String) -> Int? {
      let index = self.lowerBound(of: word)
      guard index < self.sortedWords.count, self.sortedWords[index] == word else {
        return nil
      }
      return index
    }

    func contains(_ word: String) -> Bool {
      self.index(of: word) != nil
    }

    private func rank(of word: String) -> UInt32 {
      self.index(of: word).map { self.ranks[$0] } ?? .max
    }

    func completions(forPrefix prefix: String, limit: Int) -> [String] {
      var matches: [(word: String, rank: UInt32)] = []
      var index = self.lowerBound(of: prefix)
      while index < self.sortedWords.count, self.sortedWords[index].hasPrefix(prefix) {
        if self.sortedWords[index] != prefix {
          matches.append((word: self.sortedWords[index], rank: self.ranks[index]))
        }
        index += 1
        if matches.count >= 40 { break }
      }
      return matches
        .sorted { $0.rank < $1.rank }
        .prefix(limit)
        .map(\.word)
    }

    func corrections(for word: String) -> [String] {
      guard !self.contains(word) else { return [] }
      var candidates = Set<String>()

      let normalized = WordDictionary.normalize(word)
      if normalized != word {
        var index = self.normalizedLowerBound(of: normalized)
        while index < self.normalizedKeys.count, self.normalizedKeys[index] == normalized {
          candidates.insert(self.sortedWords[Int(self.normalizedWordIndices[index])])
          index += 1
        }
      }

      let characters = Array(word)
      // One deletion.
      for position in characters.indices {
        var variant = characters
        variant.remove(at: position)
        let candidate = String(variant)
        if self.contains(candidate) {
          candidates.insert(candidate)
        }
      }
      // One adjacent transposition.
      if characters.count > 1 {
        for position in 0..<(characters.count - 1) {
          var variant = characters
          variant.swapAt(position, position + 1)
          let candidate = String(variant)
          if self.contains(candidate) {
            candidates.insert(candidate)
          }
        }
      }
      // Arabic letter confusions, one position at a time.
      for position in characters.indices {
        for replacement in WordDictionary.confusionVariants(of: characters[position]) {
          var variant = characters
          variant[position] = replacement
          let candidate = String(variant)
          if self.contains(candidate) {
            candidates.insert(candidate)
          }
        }
      }
      candidates.remove(word)
      return candidates.sorted { lhs, rhs in
        let leftDistance = WordDictionary.editDistance(word, lhs)
        let rightDistance = WordDictionary.editDistance(word, rhs)
        if leftDistance != rightDistance { return leftDistance < rightDistance }
        return self.rank(of: lhs) < self.rank(of: rhs)
      }
    }

    private func normalizedLowerBound(of target: String) -> Int {
      var low = 0
      var high = self.normalizedKeys.count
      while low < high {
        let mid = (low + high) / 2
        if self.normalizedKeys[mid] < target {
          low = mid + 1
        } else {
          high = mid
        }
      }
      return low
    }
  }

  private var storage = Storage(wordsInFrequencyOrder: [])
  private var isLoading = false
  private let lock = NSLock()

  private var snapshot: Storage {
    self.lock.lock()
    defer { self.lock.unlock() }
    return self.storage
  }

  private static func readBundledWords() -> [String] {
    let bundles = [Bundle(for: WordDictionary.self), Bundle.main]
    for bundle in bundles {
      guard
        let url = bundle.url(forResource: "arabic-words", withExtension: "txt"),
        let text = try? String(contentsOf: url, encoding: .utf8)
      else { continue }
      return text.split(separator: "\n").map(String.init)
    }
    return []
  }
}
