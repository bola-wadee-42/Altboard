import Foundation

/// Post-processing that turns raw speech-to-text output into the text people expect to send.
///
/// Everything here is deterministic: no model is involved, so the same words always come out the
/// same way and nothing is invented. Each step states the change it makes, which is what keeps the
/// result predictable in a language the recogniser is still learning.
enum DictationCleanup {

  struct Options: Equatable, Sendable {
    // Defaults are the settled behaviour: only the light end punctuation is on.
    // Every word-changing step is opt-in (see SharedSettings.dictationCleanupOptions).
    var spokenCommands = false
    var removeFillers = false
    var collapseRepeats = false
    var tidyArabic = false
    var westernDigits = false
    var endPunctuation = true
  }

  static func apply(_ text: String, options: Options) -> String {
    guard !text.isEmpty else { return text }
    var result = text
    if options.spokenCommands {
      result = Self.applySelfCorrections(result)
      result = Self.applyCommands(result)
    }
    if options.removeFillers { result = Self.removeFillers(result) }
    if options.collapseRepeats { result = Self.collapseRepeats(result) }
    if options.tidyArabic || options.westernDigits {
      result = Self.tidy(result, westernDigits: options.westernDigits)
    }
    result = Self.normalizeWhitespace(result)
    let trimmed = result.trimmingCharacters(in: .whitespacesAndNewlines)
    if options.endPunctuation { return Self.appendEndPunctuation(trimmed) }
    return trimmed
  }

  // MARK: - End-of-utterance punctuation

  private static let questionStarters: Set<String> = [
    // Egyptian and standard Arabic question openers.
    "هل", "إيه", "ايه", "ليه", "إزاي", "ازاي", "فين", "مين", "إمتى", "امتى", "بكام", "كام",
    // English question openers.
    "what", "why", "how", "when", "where", "who", "which", "is", "are", "was", "were",
    "do", "does", "did", "can", "could", "should", "would", "have", "has",
  ]

  /// One light touch at the very end of a dictation: if the last sentence trails off with no
  /// closing mark, give it one — "؟" when the sentence plainly opens with a question word,
  /// "." otherwise. Words are never changed, and text that already ends with punctuation, a
  /// closing bracket or an emoji is left exactly as it is (the Apple engine already adds its
  /// own punctuation, so for it this step is a no-op). Fragments shorter than two words are
  /// left alone — a dictated name is not a sentence.
  private static func appendEndPunctuation(_ text: String) -> String {
    guard let last = text.last, last.isLetter || last.isNumber else { return text }

    // Judge only the final sentence: everything after the last newline.
    let sentence = text.split(separator: "\n", omittingEmptySubsequences: true).last.map(String.init) ?? text
    let words = sentence.split(whereSeparator: { $0 == " " || $0 == "\t" })
    guard words.count >= 2 else { return text }

    let firstWord = String(words[0]).trimmingCharacters(in: CharacterSet.punctuationCharacters)
    let isQuestion = Self.questionStarters.contains(firstWord)
      || Self.questionStarters.contains(firstWord.lowercased())
    let containsArabic = sentence.unicodeScalars.contains { (0x0600 ... 0x06FF).contains($0.value) }
    let mark = isQuestion ? (containsArabic ? "\u{061F}" : "?") : "."
    return text + mark
  }

  // MARK: - Spoken punctuation

  private struct Command: Sendable {
    let phrase: String
    let symbol: String
    /// A word that is also ordinary vocabulary ("نقطة", "period") only counts as a command at the
    /// end of a clause, so "دي نقطة مهمة" keeps its meaning.
    let needsClauseEnd: Bool
  }

  private static let commands: [Command] = [
    Command(phrase: "فاصلة منقوطة", symbol: "\u{061B}", needsClauseEnd: false),
    Command(phrase: "فاصله منقوطه", symbol: "\u{061B}", needsClauseEnd: false),
    Command(phrase: "علامة استفهام", symbol: "\u{061F}", needsClauseEnd: false),
    Command(phrase: "علامه استفهام", symbol: "\u{061F}", needsClauseEnd: false),
    Command(phrase: "علامة سؤال", symbol: "\u{061F}", needsClauseEnd: false),
    Command(phrase: "علامه سؤال", symbol: "\u{061F}", needsClauseEnd: false),
    Command(phrase: "علامة تعجب", symbol: "!", needsClauseEnd: false),
    Command(phrase: "علامه تعجب", symbol: "!", needsClauseEnd: false),
    Command(phrase: "نقطتين رأسيتين", symbol: ":", needsClauseEnd: false),
    Command(phrase: "نقطتين", symbol: ":", needsClauseEnd: false),
    Command(phrase: "نقطتان", symbol: ":", needsClauseEnd: false),
    Command(phrase: "ثلاث نقاط", symbol: "\u{2026}", needsClauseEnd: false),
    Command(phrase: "ثلاث نقط", symbol: "\u{2026}", needsClauseEnd: false),
    Command(phrase: "سطر جديد", symbol: "\n", needsClauseEnd: false),
    Command(phrase: "سطرجديد", symbol: "\n", needsClauseEnd: false),
    Command(phrase: "فقرة جديدة", symbol: "\n\n", needsClauseEnd: false),
    Command(phrase: "فقره جديده", symbol: "\n\n", needsClauseEnd: false),
    Command(phrase: "باراجراف", symbol: "\n\n", needsClauseEnd: false),
    Command(phrase: "براجراف", symbol: "\n\n", needsClauseEnd: false),
    Command(phrase: "new paragraph", symbol: "\n\n", needsClauseEnd: false),
    Command(phrase: "new line", symbol: "\n", needsClauseEnd: false),
    Command(phrase: "newline", symbol: "\n", needsClauseEnd: false),
    Command(phrase: "question mark", symbol: "?", needsClauseEnd: false),
    Command(phrase: "exclamation mark", symbol: "!", needsClauseEnd: false),
    Command(phrase: "exclamation point", symbol: "!", needsClauseEnd: false),
    Command(phrase: "semicolon", symbol: ";", needsClauseEnd: false),
    Command(phrase: "colon", symbol: ":", needsClauseEnd: false),
    Command(phrase: "full stop", symbol: ".", needsClauseEnd: false),
    Command(phrase: "open parenthesis", symbol: "(", needsClauseEnd: false),
    Command(phrase: "close parenthesis", symbol: ")", needsClauseEnd: false),
    Command(phrase: "نقطة", symbol: ".", needsClauseEnd: true),
    Command(phrase: "نقطه", symbol: ".", needsClauseEnd: true),
    Command(phrase: "فاصلة", symbol: "\u{060C}", needsClauseEnd: true),
    Command(phrase: "فاصله", symbol: "\u{060C}", needsClauseEnd: true),
    Command(phrase: "period", symbol: ".", needsClauseEnd: true),
    Command(phrase: "comma", symbol: ",", needsClauseEnd: true),
  ]

  private static let correctionPhrases = [
    "امسح اللي قلته",
    "امسح اللي قلتيه",
    "امسح الجملة",
    "امسح كده",
    "امسح",
    "شطب",
    "الغاء",
    "كأني ما قلتش",
    "كني ما قلتش",
    "كاني ما قلتش",
    "scratch that",
    "delete that",
    "strike that",
    "forget that",
  ]

  private static let fillerPhrases = [
    "اممم",
    "امم",
    "إمم",
    "اهه",
    "آآآ",
    "آآ",
    "ااا",
    "أأأ",
    "uhh",
    "uh",
    "umm",
    "um",
    "erm",
    "er",
    "hmm",
    "mmm",
  ]

  private static let anyCommandRegex = Self.makeRegex(for: Self.commands.filter { !$0.needsClauseEnd }.map(\.phrase))
  private static let clauseCommandRegex = Self.makeRegex(for: Self.commands.filter(\.needsClauseEnd).map(\.phrase))
  private static let correctionRegex = Self.makeRegex(for: Self.correctionPhrases)
  private static let fillerRegex = Self.makeRegex(for: Self.fillerPhrases)
  private static let repeatRegex = try! NSRegularExpression(
    pattern: #"(?<![\p{L}\p{N}_])(\S+)([ \t]+)\1(?![\p{L}\p{N}_])"#,
    options: [.caseInsensitive],
  )
  private static let spaceBeforePunctuationRegex = try! NSRegularExpression(
    pattern: #"[ \t]+([.,!?:;\x{060C}\x{061B}\x{061F}\x{2026}])"#,
  )
  private static let arabicPunctuationSpacingRegex = try! NSRegularExpression(
    pattern: #"([\x{060C}\x{061B}\x{061F}])(?=[\p{L}])"#,
  )
  private static let arabicSentenceMarkSpacingRegex = try! NSRegularExpression(
    pattern: #"(?<=[\p{Script=Arabic}])([.!?\x{2026}])(?=\S)"#,
  )
  private static let doubleSpaceRegex = try! NSRegularExpression(pattern: #"[ \t]{2,}"#)
  private static let spaceBeforeNewlineRegex = try! NSRegularExpression(pattern: #"[ \t]+\n"#)
  private static let spaceAfterNewlineRegex = try! NSRegularExpression(pattern: #"\n[ \t]+"#)
  private static let stackedNewlinesRegex = try! NSRegularExpression(pattern: #"\n{3,}"#)

  private static let symbols: [String: String] = {
    var map = [String: String]()
    for command in Self.commands {
      map[command.phrase.lowercased()] = command.symbol
    }
    return map
  }()

  private static let digitMap: [Character: Character] = {
    var map = [Character: Character]()
    let ascii = Array("0123456789")
    let arabicIndic = Array("\u{0660}\u{0661}\u{0662}\u{0663}\u{0664}\u{0665}\u{0666}\u{0667}\u{0668}\u{0669}")
    let extended = Array("\u{06F0}\u{06F1}\u{06F2}\u{06F3}\u{06F4}\u{06F5}\u{06F6}\u{06F7}\u{06F8}\u{06F9}")
    for index in 0 ..< 10 {
      map[arabicIndic[index]] = ascii[index]
      map[extended[index]] = ascii[index]
    }
    return map
  }()

  private static let sentenceEnders: Set<Character> = [".", "!", "?", "\u{061F}", "\u{2026}", "\n"]

  private static let terminators: Set<Character> = [
    ".", ",", "!", "?", ":", ";", "\u{060C}", "\u{061B}", "\u{061F}", "\u{2026}", "\n", ")", "]", "}",
  ]

  private static func makeRegex(for phrases: [String]) -> NSRegularExpression {
    let alternation = phrases
      .sorted { $0.count > $1.count }
      .map { NSRegularExpression.escapedPattern(for: $0) }
      .joined(separator: "|")
    return try! NSRegularExpression(
      pattern: "(?<![\\p{L}\\p{N}_])(?:\(alternation))(?![\\p{L}\\p{N}_])",
      options: [.caseInsensitive],
    )
  }

  private static func applyCommands(_ text: String) -> String {
    let source = text as NSString
    let fullRange = NSRange(location: 0, length: source.length)
    var matches: [(range: NSRange, symbol: String, needsClauseEnd: Bool)] = []
    for (regex, needsClauseEnd) in [(Self.anyCommandRegex, false), (Self.clauseCommandRegex, true)] {
      regex.enumerateMatches(in: text, range: fullRange) { match, _, _ in
        guard let match else { return }
        let phrase = source.substring(with: match.range).lowercased()
        guard let symbol = Self.symbols[phrase] else { return }
        matches.append((match.range, symbol, needsClauseEnd))
      }
    }
    guard !matches.isEmpty else { return text }

    var result = text
    var boundary = Int.max
    for match in matches.sorted(by: { $0.range.location > $1.range.location }) {
      guard match.range.location + match.range.length <= boundary else { continue }
      if match.needsClauseEnd {
        let rest = source.substring(from: match.range.location + match.range.length)
        guard Self.isClauseEnd(rest) else { continue }
      }
      guard let range = Range(match.range, in: result) else { continue }
      result.replaceSubrange(range, with: match.symbol)
      boundary = match.range.location
    }
    return result
  }

  private static func isClauseEnd(_ rest: String) -> Bool {
    let trimmed = rest.drop { $0 == " " || $0 == "\t" }
    if trimmed.isEmpty { return true }
    if let first = trimmed.first, Self.terminators.contains(first) { return true }
    let lowered = trimmed.lowercased()
    return Self.commands.contains { lowered.hasPrefix($0.phrase.lowercased()) }
  }

  private static func applySelfCorrections(_ text: String) -> String {
    var result = text
    while true {
      let source = result as NSString
      let fullRange = NSRange(location: 0, length: source.length)
      guard let match = Self.correctionRegex.firstMatch(in: result, range: fullRange) else { return result }
      let prefix = source.substring(to: match.range.location)
      let suffix = source.substring(from: match.range.location + match.range.length)
      var kept = ""
      if let lastEnd = prefix.lastIndex(where: { Self.sentenceEnders.contains($0) }) {
        kept = String(prefix[...lastEnd])
      }
      result = kept + suffix
    }
  }

  // MARK: - Fillers and repeats

  private static func removeFillers(_ text: String) -> String {
    var result = text
    for _ in 0 ..< 3 {
      let next = Self.fillerRegex.stringByReplacingMatches(
        in: result,
        range: NSRange(result.startIndex..., in: result),
        withTemplate: "",
      )
      if next == result { return result }
      result = next
    }
    return result
  }

  private static func collapseRepeats(_ text: String) -> String {
    var result = text
    for _ in 0 ..< 3 {
      let next = Self.repeatRegex.stringByReplacingMatches(
        in: result,
        range: NSRange(result.startIndex..., in: result),
        withTemplate: "$1",
      )
      if next == result { return result }
      result = next
    }
    return result
  }

  // MARK: - Tidying

  private static func tidy(_ text: String, westernDigits: Bool) -> String {
    var result = text.replacingOccurrences(of: "\u{0640}", with: "")
    result = Self.replace(Self.spaceBeforePunctuationRegex, in: result, with: "$1")
    if westernDigits {
      result = String(result.map { Self.digitMap[$0] ?? $0 })
    }
    result = Self.replace(Self.arabicPunctuationSpacingRegex, in: result, with: "$1 ")
    result = Self.replace(Self.arabicSentenceMarkSpacingRegex, in: result, with: "$1 ")
    return result
  }

  private static func normalizeWhitespace(_ text: String) -> String {
    var result = Self.replace(Self.doubleSpaceRegex, in: text, with: " ")
    result = Self.replace(Self.spaceBeforeNewlineRegex, in: result, with: "\n")
    result = Self.replace(Self.spaceAfterNewlineRegex, in: result, with: "\n")
    result = Self.replace(Self.stackedNewlinesRegex, in: result, with: "\n\n")
    return result
  }

  private static func replace(_ regex: NSRegularExpression, in text: String, with template: String) -> String {
    regex.stringByReplacingMatches(
      in: text,
      range: NSRange(text.startIndex..., in: text),
      withTemplate: template,
    )
  }
}
