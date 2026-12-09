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
/// Performance is a hard requirement (the keyboard must never feel heavier):
/// the list loads once, off the main thread; membership is a Set lookup;
/// completions are a binary search over a sorted array plus a short walk;
/// correction candidates come from deletion/transposition/letter-swap variants
/// checked against the Set — never a scan of the whole list.
final class WordDictionary: @unchecked Sendable {

  /// The one Arabic dictionary the app and keyboard share.
  static let arabic = WordDictionary()

  init() {}

  /// Builds a dictionary from words in frequency order (most frequent first).
  /// Used for the bundled list and directly by tests.
  init(wordsInFrequencyOrder words: [String]) {
    self.install(words)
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
      self.install(words)
      self.lock.lock()
      self.isLoaded = true
      self.isLoading = false
      self.lock.unlock()
    }
  }

  // MARK: - Lookups

  /// Exact membership: the word as written is a dictionary word.
  func contains(_ word: String) -> Bool {
    guard self.isLoaded else { return false }
    return self.wordSet.contains(word)
  }

  /// Completions for a partial word, most frequent first.
  func completions(forPrefix prefix: String, limit: Int = 6) -> [String] {
    guard prefix.count >= 2, self.isLoaded else { return [] }
    let words = self.sortedWords
    // Binary search for the first word >= prefix; every word carrying the
    // prefix sits in one contiguous run from there.
    var low = 0
    var high = words.count
    while low < high {
      let mid = (low + high) / 2
      if words[mid] < prefix {
        low = mid + 1
      } else {
        high = mid
      }
    }
    var matches: [String] = []
    var index = low
    while index < words.count, words[index].hasPrefix(prefix) {
      if words[index] != prefix {
        matches.append(words[index])
      }
      index += 1
      if matches.count >= 40 { break }
    }
    return Array(
      matches
        .sorted { (self.frequencyRank[$0] ?? .max) < (self.frequencyRank[$1] ?? .max) }
        .prefix(limit),
    )
  }

  /// Correction candidates for a word that is NOT in the dictionary, best
  /// first: smallest edit distance, then most frequent. Generated from the
  /// classic cheap variant families — one deletion, one adjacent
  /// transposition, the common Arabic letter confusions (ة/ه، ى/ي، hamza
  /// forms) — plus anything whose normalised form matches, so a word typed
  /// without its hamza still finds its dictionary spelling.
  func corrections(for word: String) -> [String] {
    guard self.isLoaded, !self.wordSet.contains(word) else { return [] }
    var candidates = Set<String>()

    let normalized = Self.normalize(word)
    if normalized != word, let matches = self.normalizedIndex[normalized] {
      candidates.formUnion(matches)
    }

    let characters = Array(word)
    // One deletion.
    for index in characters.indices {
      var variant = characters
      variant.remove(at: index)
      let candidate = String(variant)
      if self.wordSet.contains(candidate) {
        candidates.insert(candidate)
      }
    }
    // One adjacent transposition.
    if characters.count > 1 {
      for index in 0..<(characters.count - 1) {
        var variant = characters
        variant.swapAt(index, index + 1)
        let candidate = String(variant)
        if self.wordSet.contains(candidate) {
          candidates.insert(candidate)
        }
      }
    }
    // Arabic letter confusions, one position at a time.
    for index in characters.indices {
      for replacement in Self.confusionVariants(of: characters[index]) {
        var variant = characters
        variant[index] = replacement
        let candidate = String(variant)
        if self.wordSet.contains(candidate) {
          candidates.insert(candidate)
        }
      }
    }
    candidates.remove(word)
    return candidates.sorted { lhs, rhs in
      let leftDistance = Self.editDistance(word, lhs)
      let rightDistance = Self.editDistance(word, rhs)
      if leftDistance != rightDistance { return leftDistance < rightDistance }
      return (self.frequencyRank[lhs] ?? .max) < (self.frequencyRank[rhs] ?? .max)
    }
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

  private static func confusionVariants(of character: Character) -> [Character] {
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

  private var wordSet = Set<String>()
  private var sortedWords: [String] = []
  private var frequencyRank: [String: Int] = [:]
  private var normalizedIndex: [String: [String]] = [:]
  private var isLoading = false
  private let lock = NSLock()

  private func install(_ words: [String]) {
    self.wordSet = Set(words)
    self.sortedWords = words.sorted()
    self.frequencyRank = Dictionary(
      words.enumerated().map { ($1, $0) },
      uniquingKeysWith: { first, _ in first },
    )
    var index: [String: [String]] = [:]
    for word in words {
      let key = Self.normalize(word)
      if key != word {
        index[key, default: []].append(word)
      }
    }
    self.normalizedIndex = index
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
