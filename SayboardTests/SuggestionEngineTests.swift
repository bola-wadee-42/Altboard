import Foundation
import Testing

@Suite("SuggestionEngine")
@MainActor
struct SuggestionEngineTests {

  /// A small frequency-ordered fixture: the engine's real list has 44k words,
  /// but every rule it follows can be pinned against these few.
  private static let fixtureWords = [
    "السلام", "عليكم", "المستشفى", "المدرسة", "كلمة", "كتاب", "أكل", "باب",
    "بيت", "عايز", "رايح", "دكتور", "صباح", "الخير",
  ]

  private func makeEngine(
    defaults: UserDefaults,
    provider: WordSuggestionProvider? = nil,
  ) -> SuggestionEngine {
    SuggestionEngine(
      arabic: WordDictionary(wordsInFrequencyOrder: Self.fixtureWords),
      learned: LearnedWords(settings: SharedSettings(defaults: defaults)),
      englishProvider: provider,
    )
  }

  private func freshDefaults() throws -> UserDefaults {
    try #require(UserDefaults(suiteName: "suggestion-tests-\(UUID().uuidString)"))
  }

  // MARK: - Current word

  @Test
  func `current word is the letter run before the caret`() {
    #expect(SuggestionEngine.currentWord(in: "hello wor") == "wor")
    #expect(SuggestionEngine.currentWord(in: "hello ") == "")
    #expect(SuggestionEngine.currentWord(in: "abc,def") == "def")
    #expect(SuggestionEngine.currentWord(in: "مرحبا بال") == "بال")
    #expect(SuggestionEngine.currentWord(in: "") == "")
    #expect(SuggestionEngine.currentWord(in: nil) == "")
  }

  // MARK: - Dictionary

  @Test
  func `dictionary membership and completions follow frequency order`() {
    let dictionary = WordDictionary(wordsInFrequencyOrder: Self.fixtureWords)
    #expect(dictionary.contains("كلمة"))
    #expect(!dictionary.contains("كلمه"))
    #expect(dictionary.completions(forPrefix: "المس") == ["المستشفى"])
    #expect(dictionary.completions(forPrefix: "الم") == ["المستشفى", "المدرسة"])
  }

  @Test
  func `corrections cover the classic Arabic typos`() {
    let dictionary = WordDictionary(wordsInFrequencyOrder: Self.fixtureWords)
    // ة written as ه.
    #expect(dictionary.corrections(for: "كلمه").first == "كلمة")
    // Hamza dropped.
    #expect(dictionary.corrections(for: "اكل").first == "أكل")
    // Doubled letter (one deletion).
    #expect(dictionary.corrections(for: "كتااب").first == "كتاب")
    // Adjacent transposition.
    #expect(dictionary.corrections(for: "كتبا").first == "كتاب")
    // A dictionary word is never a correction candidate for itself.
    #expect(dictionary.corrections(for: "كلمة").isEmpty)
  }

  @Test
  func `the bundled Arabic list loads and knows his world`() throws {
    let bundle = Bundle(for: WordDictionary.self)
    let url = try #require(bundle.url(forResource: "arabic-words", withExtension: "txt"))
    let text = try String(contentsOf: url, encoding: .utf8)
    let words = text.split(separator: "\n").map(String.init)
    #expect(words.count > 40_000)
    let dictionary = WordDictionary(wordsInFrequencyOrder: words)
    #expect(dictionary.contains("المستشفى"))
    #expect(dictionary.contains("السلام"))
    #expect(dictionary.completions(forPrefix: "المست").contains("المستشفى"))
  }

  // MARK: - Learned words

  @Test
  func `a word is learned after three uses, and survives a reload`() throws {
    let defaults = try self.freshDefaults()
    let learned = LearnedWords(settings: SharedSettings(defaults: defaults))
    learned.recordUse(of: "بولا")
    learned.recordUse(of: "بولا")
    #expect(!learned.isLearned("بولا"))
    learned.recordUse(of: "بولا")
    #expect(learned.isLearned("بولا"))

    let reloaded = LearnedWords(settings: SharedSettings(defaults: defaults))
    #expect(reloaded.isLearned("بولا"))
    #expect(reloaded.completions(forPrefix: "بو") == ["بولا"])
  }

  @Test
  func `keeping a word teaches it immediately`() throws {
    let defaults = try self.freshDefaults()
    let learned = LearnedWords(settings: SharedSettings(defaults: defaults))
    learned.learnImmediately("احمد")
    #expect(learned.isLearned("احمد"))
  }

  // MARK: - Autocorrect decisions

  @Test
  func `autocorrect fixes the one clear typo`() throws {
    let engine = self.makeEngine(defaults: try self.freshDefaults())
    #expect(engine.autocorrect(for: "كلمه") == "كلمة")
    #expect(engine.autocorrect(for: "اكل") == "أكل")
  }

  @Test
  func `autocorrect keeps its hands off known, learned, short and tied words`() throws {
    let defaults = try self.freshDefaults()
    let engine = self.makeEngine(defaults: defaults)
    // In the dictionary.
    #expect(engine.autocorrect(for: "كلمة") == nil)
    // Too short to judge.
    #expect(engine.autocorrect(for: "اب") == nil)
    // Learned words are never corrected away.
    engine.learned.learnImmediately("كلمه")
    #expect(engine.autocorrect(for: "كلمه") == nil)
  }

  @Test
  func `autocorrect refuses a tie`() throws {
    let defaults = try self.freshDefaults()
    let engine = SuggestionEngine(
      arabic: WordDictionary(wordsInFrequencyOrder: ["كتابا", "كتبان"]),
      learned: LearnedWords(settings: SharedSettings(defaults: defaults)),
    )
    // كتابان is one deletion away from both كتابا and كتبان — no clear winner.
    #expect(engine.autocorrect(for: "كتابان") == nil)
  }

  @Test
  func `learned completions outrank the dictionary in suggestions`() throws {
    let defaults = try self.freshDefaults()
    let engine = self.makeEngine(defaults: defaults)
    engine.learned.learnImmediately("المسؤول")
    #expect(engine.suggestions(for: "المس").first == "المسؤول")
    #expect(engine.suggestions(for: "المس").contains("المستشفى"))
  }

  // MARK: - English through a stub provider

  private final class StubProvider: WordSuggestionProvider {
    func isKnownWord(_ word: String) -> Bool { word == "hello" || word == "world" }
    func completions(forPartialWord word: String) -> [String] {
      word == "hel" ? ["hello", "help"] : []
    }
    func guesses(forWord word: String) -> [String] {
      word.lowercased() == "teh" ? ["the"] : []
    }
  }

  @Test
  func `english suggestions and autocorrect come from the provider`() throws {
    let engine = self.makeEngine(defaults: try self.freshDefaults(), provider: StubProvider())
    #expect(engine.isKnown("hello"))
    #expect(!engine.isKnown("teh"))
    #expect(engine.suggestions(for: "hel") == ["hello", "help"])
    #expect(engine.autocorrect(for: "teh") == "the")
    #expect(engine.autocorrect(for: "Teh") == "The")
    #expect(engine.autocorrect(for: "hello") == nil)
  }

  @Test
  func `the toggles default on`() throws {
    let settings = SharedSettings(defaults: try self.freshDefaults())
    #expect(settings.autocorrectEnabled)
    #expect(settings.suggestionBarEnabled)
    settings.autocorrectEnabled = false
    #expect(!settings.autocorrectEnabled)
  }
}
