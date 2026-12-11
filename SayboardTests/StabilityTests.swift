import Foundation
import Testing

/// 1.26.0 stability overhaul: the internals changed (compact dictionary
/// storage, suggestion memo, clipboard decode cache, learned-words cap)
/// and the behaviour must not have. These pin the seams the overhaul
/// touched; the pre-existing suites pin everything else.
@Suite("Stability")
@MainActor
struct StabilityTests {

  private func freshDefaults() throws -> UserDefaults {
    try #require(UserDefaults(suiteName: "stability-tests-\(UUID().uuidString)"))
  }

  // MARK: - Compact dictionary storage

  @Test
  func `compact dictionary keeps membership, completion and correction order`() {
    // Frequency order deliberately disagrees with alphabetical order, and
    // two words share a normalised form, so rank and normalised-index
    // lookups both have something to prove.
    let dictionary = WordDictionary(wordsInFrequencyOrder: [
      "المدرسة", "كلمة", "أكل", "اكل", "المستشفى", "كتاب", "باب",
    ])
    #expect(dictionary.contains("أكل"))
    #expect(dictionary.contains("اكل"))
    #expect(!dictionary.contains("كلمه"))
    // Most frequent first, not alphabetical: المدرسة (rank 0) before
    // المستشفى (rank 4), the reverse of sorted order.
    #expect(dictionary.completions(forPrefix: "الم") == ["المدرسة", "المستشفى"])
    // ة written as ه finds its dictionary spelling through the normalised
    // index; hamza dropped likewise.
    #expect(dictionary.corrections(for: "كلمه").first == "كلمة")
    #expect(dictionary.corrections(for: "المدرسه").first == "المدرسة")
  }

  @Test
  func `suggestions memo never serves a stale answer after learning`() throws {
    let defaults = try self.freshDefaults()
    let engine = SuggestionEngine(
      arabic: WordDictionary(wordsInFrequencyOrder: ["المدرسة", "المستشفى"]),
      learned: LearnedWords(settings: SharedSettings(defaults: defaults)),
    )
    #expect(engine.suggestions(for: "الم") == ["المدرسة", "المستشفى"])
    // Same word again: memo hit, same answer.
    #expect(engine.suggestions(for: "الم") == ["المدرسة", "المستشفى"])
    // Teaching a word invalidates the memo: his word now leads the bar.
    engine.learned.learnImmediately("المنزل")
    #expect(engine.suggestions(for: "الم").first == "المنزل")
  }

  // MARK: - Learned-words cap

  @Test
  func `learned words prune unlearned counters past the cap, never learned words`() throws {
    let defaults = try self.freshDefaults()
    let settings = SharedSettings(defaults: defaults)
    var entries: [String: LearnedWordEntry] = ["بولا": LearnedWordEntry(count: 9, form: "بولا")]
    for index in 0..<6_100 {
      entries["word\(index)"] = LearnedWordEntry(count: 1, form: "word\(index)")
    }
    settings.learnedWordEntries = entries

    let learned = LearnedWords(settings: settings)
    learned.recordUse(of: "جديد")

    let reloaded = LearnedWords(settings: settings)
    #expect(reloaded.isLearned("بولا"))
    #expect(reloaded.count(for: "جديد") == 1)
    // The store was pruned back to the cap on persist.
    #expect(settings.learnedWordEntries.count <= 6_000)
  }

  // MARK: - Clipboard history decode cache

  @Test
  func `clipboard entries cache never goes stale across writes`() throws {
    let defaults = try self.freshDefaults()
    ClipboardHistory.record("أول", defaults: defaults)
    #expect(ClipboardHistory.entries(defaults: defaults).map(\.text) == ["أول"])
    // Second read is the cache-hit path; a write must still show through.
    #expect(ClipboardHistory.entries(defaults: defaults).map(\.text) == ["أول"])
    ClipboardHistory.record("تاني", defaults: defaults)
    #expect(ClipboardHistory.entries(defaults: defaults).map(\.text) == ["تاني", "أول"])

    let first = try #require(ClipboardHistory.entries(defaults: defaults).first)
    ClipboardHistory.setPinned(true, id: first.id, defaults: defaults)
    #expect(ClipboardHistory.entries(defaults: defaults).first?.isPinned == true)

    ClipboardHistory.delete(id: first.id, defaults: defaults)
    #expect(ClipboardHistory.entries(defaults: defaults).map(\.text) == ["أول"])
  }

  // MARK: - Keyboard trace

  @Test
  func `keyboard trace is a bounded ring buffer with footprints`() {
    // Writes go to the shared defaults; assert shape, not exact contents,
    // so the test is safe beside a real install's trace.
    KeyboardTrace.add("stability test")
    let text = KeyboardTrace.text()
    #expect(text.contains("stability test footprint="))
    #expect(text.split(separator: "\n").count <= 40)
  }
}
