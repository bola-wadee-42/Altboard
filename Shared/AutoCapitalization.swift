import Foundation

/// English shift behaviour done the way every other keyboard does it
/// (1.28.0, feature harvest): one tap arms shift for ONE letter, a quick
/// double-tap locks caps, and sentence starts capitalize themselves.
/// Before this, shift was a plain toggle that stayed on until he
/// remembered to turn it off, and every sentence start was manual.
/// Arabic has no case and never touches any of this.
enum ShiftState: Equatable {
  case off
  /// Armed for the next letter only (manual tap or auto-capitalization).
  case oneShot
  case capsLock

  var isShifted: Bool { self != .off }
}

/// The host field's capitalization wish, mirrored from
/// `UITextAutocapitalizationType` without dragging UIKit into Shared.
enum CapitalizationMode: Equatable {
  case none
  case words
  case sentences
  case allCharacters
}

enum ShiftLogic {

  /// A second tap inside this window means caps lock, like the system
  /// keyboard. Slower than that, the second tap just turns shift off.
  static let doubleTapWindow: TimeInterval = 0.35

  /// One tap on the shift key.
  static func tapped(
    state: ShiftState,
    now: TimeInterval,
    lastTapAt: TimeInterval?,
  ) -> ShiftState {
    switch state {
    case .off:
      return .oneShot
    case .oneShot:
      if let lastTapAt, now - lastTapAt <= Self.doubleTapWindow {
        return .capsLock
      }
      return .off
    case .capsLock:
      return .off
    }
  }

  /// A letter was just typed: one-shot shift spends itself, caps lock
  /// stays until he turns it off.
  static func letterTyped(state: ShiftState) -> ShiftState {
    state == .oneShot ? .off : state
  }

  /// Should shift arm itself for the next letter, given the text in
  /// front of the caret and the field's capitalization mode? Only ever
  /// consulted while shift is off, so it never fights a manual choice
  /// of caps lock; a manual un-shift at a sentence start lasts until
  /// the next word boundary, same as the system keyboard.
  static func shouldAutoShift(
    contextBefore: String?,
    mode: CapitalizationMode,
    enabled: Bool,
  ) -> Bool {
    guard enabled else { return false }
    switch mode {
    case .none:
      return false
    case .allCharacters:
      return true
    case .words:
      guard let contextBefore, !contextBefore.isEmpty else { return true }
      return contextBefore.last?.isWhitespace == true
    case .sentences:
      return Self.isSentenceStart(contextBefore)
    }
  }

  /// Sentence start: nothing before the caret, a fresh line, or a
  /// sentence-ending mark followed by space. Arabic sentence marks
  /// count too — he code-switches mid-message.
  static func isSentenceStart(_ contextBefore: String?) -> Bool {
    guard let contextBefore, !contextBefore.isEmpty else { return true }
    if contextBefore.hasSuffix("\n") { return true }
    let trimmed = contextBefore.reversed().drop(while: { $0 == " " })
    // Only a sentence start if a space (or line break) separates the
    // mark from the caret; "word." with the caret right after the dot
    // is still the same sentence being finished.
    guard trimmed.count < contextBefore.count else { return false }
    guard let last = trimmed.first else { return true }
    return Self.sentenceEnders.contains(last)
  }

  private static let sentenceEnders: Set<Character> = [".", "!", "?", "؟", "…"]
}
