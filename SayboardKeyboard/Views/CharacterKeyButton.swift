import SwiftUI

/// A character key that types on touch-down (1.27.0), the way Bola
/// asked: the letter lands the moment his finger touches the key, not
/// when he lifts it. Until 1.26.0 these were SwiftUI Buttons, which
/// fire on release — every character waited for the lift, and fast
/// typing felt like it lagged behind his fingers.
///
/// Mechanics, mirroring DeleteKeyButton's proven press gesture:
///
/// - Touch-down inserts the base character immediately (haptic and
///   pressed fill at the same moment, so it feels responsive), taking
///   a fresh generation from the shared KeyPressCoordinator.
/// - Holding for 0.4 s with a long-press variant (ئ under ي, لا under
///   ل) replaces the just-inserted character with the variant, exactly
///   once — but only if no other text-changing press has superseded
///   this key since touch-down, so two-thumb rollover can never make
///   the replacement delete the wrong character. The layout also
///   verifies the document suffix before deleting (see
///   CharacterKeyPress).
/// - Release inserts nothing. Sliding off the key no longer cancels
///   the character — it already landed on touch-down, which is the
///   behaviour he asked for.
/// - Rollover: each key owns its gesture, so pressing a second key
///   while the first is still down inserts both, in press order.
struct CharacterKeyButton: View {

  let symbol: String
  var fontSize: CGFloat?
  var fixedWidth: CGFloat
  var fillColor: Color?
  var pressedFillColor: Color?
  var keyHeight: CGFloat
  /// Shared with every other text-changing press; see CharacterKeyPress.
  let coordinator: KeyPressCoordinator
  /// Insert the base character (touch-down).
  let onInsert: () -> Void
  /// Replace the just-inserted base character with the long-press
  /// variant. Nil for keys without a variant.
  var onLongPressVariant: (() -> Void)?

  var body: some View {
    KeyButton.symbolText(self.symbol, fontSize: self.fontSize)
      .foregroundStyle(.primary)
      .frame(width: self.fixedWidth, height: self.keyHeight)
      .keyBackground(
        shape: .rounded,
        fill: self.isPressed
          ? (self.pressedFillColor ?? Color(.keyPressedBackground))
          : (self.fillColor ?? Color(.keyBackground)),
        isPressed: self.isPressed,
      )
      .contentShape(Rectangle())
      .gesture(self.pressGesture)
      .gatedSensoryFeedback(.selection, trigger: self.feedbackCount)
  }

  @State private var isPressed = false
  @State private var feedbackCount = 0
  @State private var press = CharacterKeyPress()
  @State private var longPressTask: Task<Void, Never>?

  /// Same hold duration the old onLongPressGesture used for variants.
  private static let longPressDuration: TimeInterval = 0.4

  private var pressGesture: some Gesture {
    DragGesture(minimumDistance: 0)
      .onChanged { _ in
        guard !self.isPressed else { return }
        self.isPressed = true
        self.feedbackCount &+= 1
        let generation = self.coordinator.nextGeneration()
        if self.press.press(generation: generation) == .insertBase {
          self.onInsert()
        }
        if self.onLongPressVariant != nil {
          self.longPressTask?.cancel()
          self.longPressTask = Task { @MainActor in
            try? await Task.sleep(
              nanoseconds: UInt64(Self.longPressDuration * 1_000_000_000),
            )
            guard !Task.isCancelled else { return }
            if
              self.press.longPressFired(
                hasVariant: true,
                currentGeneration: self.coordinator.currentGeneration,
              ) == .replaceWithVariant
            {
              self.feedbackCount &+= 1
              self.onLongPressVariant?()
            }
          }
        }
      }
      .onEnded { _ in
        guard self.isPressed else { return }
        self.isPressed = false
        self.longPressTask?.cancel()
        self.longPressTask = nil
        _ = self.press.release()
      }
  }
}
