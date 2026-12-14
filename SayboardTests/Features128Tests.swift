import Foundation
import Testing

/// 1.28.0 feature harvest: the worthwhile subset found by surveying
/// upstream/forks and other open-source iOS keyboards (see
/// FEATURES_WORKLOG.md). All typing-side, all lean, dictation untouched.
@Suite("Feature harvest (1.28.0)")
@MainActor
struct Features128Tests {

  private func freshDefaults() throws -> UserDefaults {
    try #require(UserDefaults(suiteName: "features128-tests-\(UUID().uuidString)"))
  }

  // MARK: - Shift / auto-capitalization

  @Test
  func `shift tap arms one capital, double-tap locks, tap releases`() {
    #expect(ShiftLogic.tapped(state: .off, now: 10, lastTapAt: nil) == .oneShot)
    #expect(ShiftLogic.tapped(state: .oneShot, now: 10.2, lastTapAt: 10) == .capsLock)
    #expect(ShiftLogic.tapped(state: .oneShot, now: 11, lastTapAt: 10) == .off)
    #expect(ShiftLogic.tapped(state: .capsLock, now: 12, lastTapAt: 10) == .off)
  }

  @Test
  func `one-shot shift spends itself on the letter, caps lock stays`() {
    #expect(ShiftLogic.letterTyped(state: .oneShot) == .off)
    #expect(ShiftLogic.letterTyped(state: .capsLock) == .capsLock)
    #expect(ShiftLogic.letterTyped(state: .off) == .off)
  }

  @Test
  func `sentence starts auto-shift, mid-sentence does not`() {
    #expect(ShiftLogic.shouldAutoShift(contextBefore: nil, mode: .sentences, enabled: true))
    #expect(ShiftLogic.shouldAutoShift(contextBefore: "", mode: .sentences, enabled: true))
    #expect(ShiftLogic.shouldAutoShift(contextBefore: "Hello. ", mode: .sentences, enabled: true))
    #expect(ShiftLogic.shouldAutoShift(contextBefore: "Really? ", mode: .sentences, enabled: true))
    #expect(ShiftLogic.shouldAutoShift(contextBefore: "تمام؟ ", mode: .sentences, enabled: true))
    #expect(ShiftLogic.shouldAutoShift(contextBefore: "line\n", mode: .sentences, enabled: true))
    #expect(!ShiftLogic.shouldAutoShift(contextBefore: "Hello ", mode: .sentences, enabled: true))
    #expect(!ShiftLogic.shouldAutoShift(contextBefore: "Hello.", mode: .sentences, enabled: true))
    #expect(!ShiftLogic.shouldAutoShift(contextBefore: "Hel", mode: .sentences, enabled: true))
  }

  @Test
  func `field capitalization mode and the setting are honoured`() {
    #expect(!ShiftLogic.shouldAutoShift(contextBefore: "", mode: .none, enabled: true))
    #expect(!ShiftLogic.shouldAutoShift(contextBefore: "", mode: .sentences, enabled: false))
    #expect(ShiftLogic.shouldAutoShift(contextBefore: "anything", mode: .allCharacters, enabled: true))
    #expect(ShiftLogic.shouldAutoShift(contextBefore: "hello ", mode: .words, enabled: true))
    #expect(!ShiftLogic.shouldAutoShift(contextBefore: "hello w", mode: .words, enabled: true))
  }

  // MARK: - Supplementary lexicon

  @Test
  func `lexicon names are known and suggested, shortcuts expand`() {
    let lexicon = SupplementaryLexicon(entries: [
      .init(userInput: "Bola", documentText: "Bola"),
      .init(userInput: "omw", documentText: "On my way!"),
      .init(userInput: "addr", documentText: "12 Nile Street, Cairo"),
    ])
    #expect(lexicon.isKnown("bola"))
    #expect(lexicon.isKnown("omw"))
    #expect(!lexicon.isKnown("Nile"))
    #expect(lexicon.completions(forPrefix: "Bo") == ["Bola"])
    #expect(lexicon.expansion(forShortcut: "OMW") == "On my way!")
    #expect(lexicon.expansion(forShortcut: "Bola") == nil)
    #expect(lexicon.expansion(forShortcut: "nope") == nil)
  }

  @Test
  func `lexicon feeds engine suggestions and blocks autocorrect`() throws {
    let defaults = try self.freshDefaults()
    let engine = SuggestionEngine(
      arabic: WordDictionary(wordsInFrequencyOrder: ["السلام"]),
      learned: LearnedWords(settings: SharedSettings(defaults: defaults)),
      bigrams: LearnedBigrams(settings: SharedSettings(defaults: defaults)),
    )
    engine.supplementary = SupplementaryLexicon(entries: [
      .init(userInput: "Ziad", documentText: "Ziad"),
    ])
    #expect(engine.isKnown("Ziad"))
    #expect(engine.suggestions(for: "Zi").contains("Ziad"))
    #expect(engine.autocorrect(for: "Ziad") == nil)
  }

  // MARK: - Learned bigrams

  @Test
  func `bigram predictions need a habit, strongest first`() throws {
    let defaults = try self.freshDefaults()
    let bigrams = LearnedBigrams(settings: SharedSettings(defaults: defaults))
    bigrams.record(previous: "صباح", next: "الخير")
    #expect(bigrams.predictions(after: "صباح").isEmpty)
    bigrams.record(previous: "صباح", next: "الخير")
    bigrams.record(previous: "صباح", next: "النور")
    bigrams.record(previous: "صباح", next: "النور")
    bigrams.record(previous: "صباح", next: "النور")
    #expect(bigrams.predictions(after: "صباح") == ["النور", "الخير"])
    #expect(bigrams.predictions(after: "مساء").isEmpty)
  }

  @Test
  func `bigrams ignore numbers and one-letter fragments, and persist`() throws {
    let defaults = try self.freshDefaults()
    let settings = SharedSettings(defaults: defaults)
    let bigrams = LearnedBigrams(settings: settings)
    bigrams.record(previous: "a", next: "the")
    bigrams.record(previous: "room", next: "42")
    bigrams.record(previous: "good", next: "morning")
    bigrams.record(previous: "good", next: "morning")
    let reloaded = LearnedBigrams(settings: settings)
    #expect(reloaded.predictions(after: "good") == ["morning"])
    #expect(reloaded.predictions(after: "room").isEmpty)
  }

  @Test
  func `previous word skips the current word and separators`() {
    #expect(SuggestionEngine.previousWord(in: "صباح الخير يا") == "الخير")
    #expect(SuggestionEngine.previousWord(in: "صباح ") == "صباح")
    #expect(SuggestionEngine.previousWord(in: "hello, wor") == "hello")
    #expect(SuggestionEngine.previousWord(in: "hello") == "")
    #expect(SuggestionEngine.previousWord(in: "") == "")
    #expect(SuggestionEngine.previousWord(in: nil) == "")
  }

  // MARK: - Recent emoji

  @Test
  func `recent emoji promote, dedupe and cap`() {
    var recents: [String] = []
    recents = RecentEmoji.recording("😂", into: recents)
    recents = RecentEmoji.recording("❤️", into: recents)
    recents = RecentEmoji.recording("😂", into: recents)
    #expect(recents == ["😂", "❤️"])
    for index in 0..<30 {
      recents = RecentEmoji.recording("e\(index)", into: recents)
    }
    #expect(recents.count == RecentEmoji.maximumRecents)
    #expect(recents.first == "e29")
  }

  @Test
  func `strip order puts recents first, favourites fill, no duplicates`() {
    let order = RecentEmoji.stripOrder(
      recents: ["🔥", "😂"],
      defaults: ["😂", "❤️", "🔥", "👍"],
    )
    #expect(order == ["🔥", "😂", "❤️", "👍"])
  }

  // MARK: - Snippet variables

  @Test
  func `snippet date and time variables expand, other braces stay`() {
    let date = Date(timeIntervalSince1970: 1_700_000_000)
    let expanded = SnippetVariables.expand(
      "التاريخ {date} والساعة {time} و{unknown}",
      now: date,
      locale: Locale(identifier: "en_US"),
    )
    #expect(!expanded.contains("{date}"))
    #expect(!expanded.contains("{time}"))
    #expect(expanded.contains("{unknown}"))
    #expect(SnippetVariables.expand("plain text", now: date) == "plain text")
  }

  // MARK: - Swipe delete

  @Test
  func `swipe left on delete fires once past the threshold`() {
    #expect(!SwipeDelete.shouldFire(translationX: -20, alreadyFired: false))
    #expect(SwipeDelete.shouldFire(translationX: -44, alreadyFired: false))
    #expect(SwipeDelete.shouldFire(translationX: -90, alreadyFired: false))
    #expect(!SwipeDelete.shouldFire(translationX: -90, alreadyFired: true))
    #expect(!SwipeDelete.shouldFire(translationX: 60, alreadyFired: false))
  }

  // MARK: - Opening state

  @Test
  func `keyboard always opens on arabic letters, never a panel`() {
    // Bola, 2026-12-14: switching to BolaBoard landed on emoji first.
    // The emoji page (and every other panel) opens only from its
    // button; every appearance starts here.
    let opening = KeyboardOpeningState.initial
    #expect(opening.typingLanguage == .arabic)
    #expect(!opening.typingPunctuation)
    #expect(!opening.showEmojiPanel)
    #expect(!opening.showClipboardHistory)
    #expect(!opening.showSnippetPanel)
    #expect(!opening.showToolsPanel)
    #expect(opening.shiftState == .off)
  }

  // MARK: - Settings defaults

  @Test
  func `auto-capitalization defaults on and persists`() throws {
    let defaults = try self.freshDefaults()
    let settings = SharedSettings(defaults: defaults)
    #expect(settings.autoCapitalizationEnabled)
    settings.autoCapitalizationEnabled = false
    #expect(!SharedSettings(defaults: defaults).autoCapitalizationEnabled)
  }
}
