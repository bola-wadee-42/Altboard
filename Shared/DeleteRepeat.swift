import Foundation

/// Gboard-style staged hold-to-delete, as pure timing/counting logic so it can be
/// unit-tested without a keyboard on screen. The keyboard's delete key drives it:
/// a tap deletes one character; holding repeats, and the repeat escalates —
/// characters, then faster characters, then whole words.
enum DeleteRepeat {

  /// How long a press must last before repeating starts at all. A shorter press
  /// is a plain tap: exactly one character, deleted on release.
  static let initialDelay: TimeInterval = 0.40

  /// Stage boundaries, measured from the moment the finger lands.
  static let fastStageStart: TimeInterval = 1.8
  static let wordStageStart: TimeInterval = 3.8

  enum Stage: Equatable {
    /// Still inside the initial delay — nothing has repeated yet.
    case waiting
    /// Stage 1: one character per tick.
    case characters
    /// Stage 2: one character per tick, faster.
    case fastCharacters
    /// Stage 3: one whole word per tick.
    case words
  }

  static func stage(elapsed: TimeInterval) -> Stage {
    if elapsed < self.initialDelay { return .waiting }
    if elapsed < self.fastStageStart { return .characters }
    if elapsed < self.wordStageStart { return .fastCharacters }
    return .words
  }

  /// Seconds between ticks in a stage. `.waiting` never ticks; its value is the
  /// initial delay itself, for callers that schedule stage by stage.
  static func interval(for stage: Stage) -> TimeInterval {
    switch stage {
    case .waiting: self.initialDelay
    case .characters: 0.085
    case .fastCharacters: 0.045
    case .words: 0.30
    }
  }

  /// How many single-character deletions remove the previous word plus the
  /// whitespace in front of it, given the text before the caret: the trailing
  /// whitespace run, then the word's letters. Falls back to 1 when the caret
  /// sits after punctuation or anything else that is not a word, so the word
  /// stage never stalls. Returns 0 only for empty context.
  static func wordDeletionCount(beforeInput context: String) -> Int {
    guard !context.isEmpty else { return 0 }
    var count = 0
    var index = context.endIndex
    // Trailing whitespace first (a word typed and then a space: "hello " deletes
    // back over the space and the word in one tick).
    while index > context.startIndex {
      let previous = context.index(before: index)
      guard Self.isWhitespace(context[previous]) else { break }
      count += 1
      index = previous
    }
    while index > context.startIndex {
      let previous = context.index(before: index)
      guard Self.isWordCharacter(context[previous]) else { break }
      count += 1
      index = previous
    }
    return count > 0 ? count : 1
  }

  /// A word character is a letter or one of its combining marks, so an Arabic
  /// word carrying diacritics still counts (and deletes) as one word.
  static func isWordCharacter(_ character: Character) -> Bool {
    character.unicodeScalars.allSatisfy { scalar in
      if scalar.properties.isAlphabetic { return true }
      switch scalar.properties.generalCategory {
      case .nonspacingMark, .spacingMark, .enclosingMark: return true
      default: return false
      }
    }
  }

  static func isWhitespace(_ character: Character) -> Bool {
    character.unicodeScalars.allSatisfy { CharacterSet.whitespaces.contains($0) }
  }
}

/// Swipe-left on the delete key deletes the previous word (1.28.0,
/// feature harvest — Gboard gesture): a quick leftward flick while the
/// finger is on delete, instead of holding through the repeat stages.
/// Pure decision so it is unit-testable; the key view owns the gesture.
enum SwipeDelete {

  /// Points of leftward travel before the swipe counts. Deliberately
  /// wider than a key so a sloppy tap or the start of a hold never
  /// triggers it.
  static let threshold: CGFloat = 44

  static func shouldFire(translationX: CGFloat, alreadyFired: Bool) -> Bool {
    !alreadyFired && translationX <= -Self.threshold
  }
}
