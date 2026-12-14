import Foundation

/// Type-on-press state machine for one character key (1.27.0).
///
/// Until 1.26.0 a character was inserted when the finger lifted, because
/// the keys were SwiftUI Buttons. Bola asked for the letter to land the
/// moment he touches the key, for speed. That changes two things:
///
/// - The base character inserts on touch-down, so release inserts
///   nothing — ever, including after a long-press variant.
/// - A long-press variant (ئ under ي, لا under ل) can no longer insert
///   *instead of* the base character; it must *replace* the character
///   already inserted, exactly once.
///
/// The replacement is only safe while the inserted character is still
/// the last thing typed. Fast two-thumb rollover breaks that: he can
/// press a second key while the first is still down, and if the first
/// key's long-press timer then fired, its deleteBackward would eat the
/// second key's character. Every text-changing press therefore takes a
/// new generation from `KeyPressCoordinator`; a key may replace its
/// character only while its own generation is still current. The layout
/// additionally verifies the document suffix before deleting, so even a
/// missed generation bump cannot delete the wrong character.
struct CharacterKeyPress: Equatable {

  enum Action: Equatable {
    case none
    /// Insert the key's base character now (touch-down).
    case insertBase
    /// Delete the just-inserted base character and insert the variant.
    case replaceWithVariant
  }

  private(set) var isDown = false
  private var generation: Int?
  private var variantFired = false

  /// Touch-down. Always inserts the base character immediately.
  mutating func press(generation: Int) -> Action {
    self.isDown = true
    self.generation = generation
    self.variantFired = false
    return .insertBase
  }

  /// The long-press timer fired while the finger is (maybe) still down.
  /// Replaces the base character with the variant only if this key is
  /// still down, has a variant, has not already replaced, and no other
  /// text-changing press has superseded it since touch-down.
  mutating func longPressFired(hasVariant: Bool, currentGeneration: Int) -> Action {
    guard
      self.isDown,
      hasVariant,
      !self.variantFired,
      self.generation == currentGeneration
    else {
      return .none
    }
    self.variantFired = true
    return .replaceWithVariant
  }

  /// Finger lifted. The character already landed on touch-down (or was
  /// replaced by the variant), so release never inserts anything.
  mutating func release() -> Action {
    self.isDown = false
    self.generation = nil
    return .none
  }
}

/// Hands out a fresh generation for every text-changing key press, so a
/// held key can tell whether anything else has been typed since it went
/// down. One instance lives on KeyboardState; character keys take a
/// generation on touch-down, and space/return/delete/suggestion/emoji/
/// snippet/clipboard insertions bump it to supersede any held key.
@MainActor
final class KeyPressCoordinator {

  private(set) var currentGeneration = 0

  @discardableResult
  func nextGeneration() -> Int {
    self.currentGeneration += 1
    return self.currentGeneration
  }
}
