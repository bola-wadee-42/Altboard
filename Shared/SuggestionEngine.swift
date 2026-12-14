import Foundation

#if canImport(UIKit)
import UIKit
#endif

/// English word knowledge, supplied by iOS's own text checker in the app and
/// the keyboard. A protocol so the engine's decisions stay testable without it.
/// Main-actor isolated, like everything that touches the text checker: in the
/// iOS 26 SDK UITextChecker and its answers live on the main actor, and every
/// real caller of this engine is a main-actor keyboard handler anyway.
@MainActor
protocol WordSuggestionProvider: AnyObject {
  func isKnownWord(_ word: String) -> Bool
  func completions(forPartialWord word: String) -> [String]
  func guesses(forWord word: String) -> [String]
}

/// The typing suggestion engine (1.25.0): suggestion-bar candidates and the
/// conservative autocorrect decision, for TYPED text only. Dictation never
/// passes through here — the keyboard only calls this from its key handlers.
///
/// Sources, in the order his words deserve: his learned words first, then the
/// bundled Arabic frequency dictionary, and iOS's text checker for English.
/// Everything here is cheap on purpose — set membership, a binary-search
/// prefix lookup, and a small cache — because it runs as he types and the
/// keyboard must not gain any lag.
@MainActor
final class SuggestionEngine {

  init(
    arabic: WordDictionary,
    learned: LearnedWords,
    englishProvider: WordSuggestionProvider? = nil,
    englishProviderFactory: (@MainActor () -> WordSuggestionProvider)? = nil,
    bigrams: LearnedBigrams = LearnedBigrams(),
  ) {
    self.arabic = arabic
    self.learnedStore = learned
    self.englishProvider = englishProvider
    self.englishProviderFactory = englishProviderFactory
    self.bigramStore = bigrams
  }

  /// His iOS supplementary lexicon (1.28.0): contact names and text
  /// replacement shortcuts, fetched by the view controller once per
  /// appearance. Names suggest and are never autocorrected; shortcuts
  /// expand on space through the layout's commit path.
  var supplementary: SupplementaryLexicon = .empty {
    didSet { self.suggestionsMemo = nil }
  }

  var bigrams: LearnedBigrams { self.bigramStore }

  /// The English provider, created on first English use when a factory was
  /// given (1.26.0): UITextChecker talks to the system spell service, and an
  /// Arabic-first keyboard should not pay its setup — or hold its caches —
  /// in the extension until he actually types English.
  private func resolvedEnglishProvider() -> WordSuggestionProvider? {
    if let englishProvider { return englishProvider }
    guard let englishProviderFactory else { return nil }
    let provider = englishProviderFactory()
    self.englishProvider = provider
    return provider
  }

  /// Drop every session cache (1.26.0). Called on a memory warning: the
  /// caches are conveniences, never state, and the extension's jetsam limit
  /// is worth more than a saved lookup.
  func shedCaches() {
    self.knownCache.removeAll()
    self.completionCache.removeAll()
    self.guessCache.removeAll()
    self.suggestionsMemo = nil
  }

  func warmUp() {
    self.arabic.loadBundledIfNeeded()
  }

  var learned: LearnedWords { self.learnedStore }

  // MARK: - Current word

  /// The word being typed: the run of word characters immediately before the
  /// caret. Empty when the caret follows a space, punctuation or an emoji.
  static func currentWord(in contextBefore: String?) -> String {
    guard let contextBefore, !contextBefore.isEmpty else { return "" }
    var characters: [Character] = []
    for character in contextBefore.reversed() {
      guard DeleteRepeat.isWordCharacter(character) else { break }
      characters.append(character)
    }
    return String(characters.reversed())
  }

  /// The word before the current one, for bigram learning/prediction
  /// (1.28.0): strip the current word and any separators in front of
  /// the caret, then take the word that remains. Empty at text start.
  static func previousWord(in contextBefore: String?) -> String {
    guard let contextBefore, !contextBefore.isEmpty else { return "" }
    var rest = Substring(contextBefore)
    let current = Self.currentWord(in: contextBefore)
    if !current.isEmpty {
      rest = rest.dropLast(current.count)
    }
    while let last = rest.last, !DeleteRepeat.isWordCharacter(last) {
      rest = rest.dropLast()
    }
    return Self.currentWord(in: String(rest))
  }

  // MARK: - Knowledge

  /// A word counts as known — and is therefore never autocorrected — when it
  /// is in the dictionary for its script, or he has taught it to the learned
  /// store. English words are known when iOS's checker knows them.
  func isKnown(_ word: String) -> Bool {
    if self.learnedStore.isLearned(word) { return true }
    if self.supplementary.isKnown(word) { return true }
    if let cached = self.knownCache[word] { return cached }
    let known = Self.isArabicWord(word)
      ? self.arabic.contains(word)
      : (self.resolvedEnglishProvider()?.isKnownWord(word) ?? false)
    if self.knownCache.count > 2_000 { self.knownCache.removeAll() }
    self.knownCache[word] = known
    return known
  }

  // MARK: - Suggestions

  /// Up to four candidates for the word being typed (the bar shows three):
  /// learned completions first, then dictionary completions; correction
  /// candidates only fill the bar when completions are scarce, so a word he
  /// is still spelling out is not drowned in guesses.
  func suggestions(for word: String) -> [String] {
    guard word.count >= 2 else { return [] }
    // One-entry memo (1.26.0): the bar recomputes on every key handler, and
    // the same word is asked about again after deletes, panel toggles and
    // suggestion taps. Keyed on the learned-words version too, so teaching
    // a word can never be served a stale answer.
    if let memo = self.suggestionsMemo,
       memo.word == word,
       memo.learnedVersion == self.learnedStore.version,
       memo.dictionaryLoaded == self.arabic.isLoaded
    {
      return memo.result
    }
    var result: [String] = []
    func appendUnique(_ candidates: [String]) {
      for candidate in candidates where candidate != word && !result.contains(candidate) {
        result.append(candidate)
      }
    }
    appendUnique(self.learnedStore.completions(forPrefix: word, limit: 3))
    appendUnique(self.supplementary.completions(forPrefix: word, limit: 3))
    if Self.isArabicWord(word) {
      appendUnique(self.arabic.completions(forPrefix: word, limit: 6))
      if result.count < 2, !self.arabic.contains(word) {
        appendUnique(self.arabic.corrections(for: word))
      }
    } else if let provider = self.resolvedEnglishProvider() {
      appendUnique(self.cachedCompletions(from: provider, for: word))
      if result.count < 2, !self.isKnown(word) {
        appendUnique(self.cachedGuesses(from: provider, for: word))
      }
    }
    let trimmed = Array(result.prefix(4))
    self.suggestionsMemo = (
      word: word,
      learnedVersion: self.learnedStore.version,
      dictionaryLoaded: self.arabic.isLoaded,
      result: trimmed,
    )
    return trimmed
  }

  // MARK: - Autocorrect

  /// The one clear correction for a finished word, or nil. Deliberately
  /// conservative, Gboard-like: the word must be unknown (dictionary words and
  /// learned words are never "fixed"), long enough to judge, free of digits
  /// and shouty casing, and there must be a single closest correction —
  /// a tie, or a best guess that is still far away, means hands off.
  func autocorrect(for word: String) -> String? {
    guard word.count >= 3 else { return nil }
    guard !word.unicodeScalars.contains(where: { $0.properties.generalCategory == .decimalNumber }) else {
      return nil
    }
    guard word == word.lowercased() || Self.isCapitalized(word) else { return nil }
    guard !self.isKnown(word) else { return nil }

    if Self.isArabicWord(word) {
      let candidates = self.arabic.corrections(for: word)
      guard let best = candidates.first else { return nil }
      let bestDistance = WordDictionary.editDistance(word, best)
      let maxDistance = word.count >= 6 ? 2 : 1
      guard bestDistance <= maxDistance else { return nil }
      if candidates.count > 1 {
        let secondDistance = WordDictionary.editDistance(word, candidates[1])
        guard bestDistance < secondDistance else { return nil }
      }
      return Self.matchCapitalization(of: word, to: best)
    }

    guard let provider = self.resolvedEnglishProvider() else { return nil }
    guard let best = self.cachedGuesses(from: provider, for: word).first else { return nil }
    let distance = WordDictionary.editDistance(word.lowercased(), best.lowercased())
    guard distance <= 2 || best.lowercased().hasPrefix(word.lowercased()) else { return nil }
    return Self.matchCapitalization(of: word, to: best)
  }

  // MARK: - Helpers

  static func isArabicWord(_ word: String) -> Bool {
    word.unicodeScalars.contains { scalar in
      (0x0600...0x06FF).contains(scalar.value)
        || (0x0750...0x077F).contains(scalar.value)
        || (0xFB50...0xFDFF).contains(scalar.value)
        || (0xFE70...0xFEFF).contains(scalar.value)
    }
  }

  private static func isCapitalized(_ word: String) -> Bool {
    guard let first = word.first, first.isUppercase else { return false }
    return word.dropFirst() == word.dropFirst().lowercased()
  }

  private static func matchCapitalization(of typed: String, to candidate: String) -> String {
    guard Self.isCapitalized(typed) else { return candidate }
    return candidate.prefix(1).uppercased() + candidate.dropFirst()
  }

  /// The text checker is the one slow source here (it talks to the system
  /// spell service), so its answers are cached per word for the session.
  private func cachedCompletions(from provider: WordSuggestionProvider, for word: String) -> [String] {
    if let cached = self.completionCache[word] { return cached }
    let result = provider.completions(forPartialWord: word)
    // Bounded like knownCache (1.26.0): these two caches used to grow for
    // the whole keyboard session, one entry per distinct partial word.
    if self.completionCache.count > 500 { self.completionCache.removeAll() }
    self.completionCache[word] = result
    return result
  }

  private func cachedGuesses(from provider: WordSuggestionProvider, for word: String) -> [String] {
    if let cached = self.guessCache[word] { return cached }
    let result = provider.guesses(forWord: word)
    if self.guessCache.count > 500 { self.guessCache.removeAll() }
    self.guessCache[word] = result
    return result
  }

  private let arabic: WordDictionary
  private let learnedStore: LearnedWords
  private let bigramStore: LearnedBigrams
  private var englishProvider: WordSuggestionProvider?
  private let englishProviderFactory: (@MainActor () -> WordSuggestionProvider)?
  private var suggestionsMemo: (word: String, learnedVersion: Int, dictionaryLoaded: Bool, result: [String])?
  private var completionCache: [String: [String]] = [:]
  private var guessCache: [String: [String]] = [:]
  private var knownCache: [String: Bool] = [:]
}

#if canImport(UIKit)
/// iOS's own text checker as the English word source. Its answers are the
/// same ones the system keyboard's dictionary would give.
@MainActor
final class TextCheckerWordProvider: WordSuggestionProvider {

  func isKnownWord(_ word: String) -> Bool {
    let range = self.checker.rangeOfMisspelledWord(
      in: word,
      range: NSRange(location: 0, length: word.utf16.count),
      startingAt: 0,
      wrap: false,
      language: Self.language,
    )
    return range.location == NSNotFound
  }

  func completions(forPartialWord word: String) -> [String] {
    self.checker.completions(
      forPartialWordRange: NSRange(location: 0, length: word.utf16.count),
      in: word,
      language: Self.language,
    ) ?? []
  }

  func guesses(forWord word: String) -> [String] {
    self.checker.guesses(
      forWordRange: NSRange(location: 0, length: word.utf16.count),
      in: word,
      language: Self.language,
    ) ?? []
  }

  private static let language = "en"
  private let checker = UITextChecker()
}
#endif
