import SwiftUI

/// The typing keyboard's delete key with the Gboard hold behaviour Bola asked for:
/// a tap deletes one character; holding repeats, and the repeat escalates —
/// character by character, then faster, then word by word (see DeleteRepeat for
/// the timings). Releasing the key stops the repeat immediately, and a press
/// released inside the initial delay is a plain tap, so normal typing never
/// triggers the repeat by accident.
struct DeleteKeyButton: View {

  var fixedWidth: CGFloat
  var fillColor: Color?
  var pressedFillColor: Color?
  var keyHeight: CGFloat?
  let onDeleteCharacter: () -> Void
  let onDeleteWord: () -> Void
  /// Called once when the finger lifts, after any tap delete — the layout
  /// refreshes its suggestion state there instead of on every repeat tick.
  var onPressEnded: () -> Void = {}

  var body: some View {
    Image(systemName: "delete.left")
      .font(.system(size: 18.kbScaled))
      .symbolVariant(self.isPressed ? .fill : .none)
      .foregroundStyle(.primary)
      .frame(width: self.fixedWidth, height: self.keyHeight ?? KeyboardChromeMetrics.keyHeight)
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
  @State private var repeater = DeleteRepeater()
  /// This press already swipe-deleted a word (1.28.0): release must
  /// not also tap-delete a character.
  @State private var didSwipeDelete = false

  private var pressGesture: some Gesture {
    DragGesture(minimumDistance: 0)
      .onChanged { value in
        if !self.isPressed {
          self.isPressed = true
          self.didSwipeDelete = false
          self.repeater.start(
            onCharacter: self.onDeleteCharacter,
            onWord: self.onDeleteWord,
            onStageChange: { self.feedbackCount &+= 1 },
          )
        }
        // Swipe left off the key: delete the previous word now,
        // instead of holding through the repeat stages (1.28.0).
        if SwipeDelete.shouldFire(
          translationX: value.translation.width,
          alreadyFired: self.didSwipeDelete,
        ) {
          self.didSwipeDelete = true
          self.repeater.cancel()
          self.feedbackCount &+= 1
          self.onDeleteWord()
        }
      }
      .onEnded { _ in
        guard self.isPressed else { return }
        self.isPressed = false
        let didRepeat = self.repeater.didRepeat
        self.repeater.cancel()
        if !didRepeat, !self.didSwipeDelete {
          // A plain tap: one character, on release — the same feel the old
          // Button-based key had.
          self.feedbackCount &+= 1
          self.onDeleteCharacter()
        }
        self.onPressEnded()
      }
  }
}

/// Drives the staged repeat while a delete key is held. Pure timing lives in
/// Shared/DeleteRepeat; this is only the timer that walks its stages.
@MainActor
final class DeleteRepeater {

  private(set) var didRepeat = false

  func start(
    onCharacter: @escaping () -> Void,
    onWord: @escaping () -> Void,
    onStageChange: @escaping () -> Void,
  ) {
    self.cancel()
    self.didRepeat = false
    let started = Date()
    self.task = Task { @MainActor in
      var lastStage = DeleteRepeat.Stage.waiting
      // Wait out the tap window first; a press released inside it never repeats.
      try? await Task.sleep(nanoseconds: Self.nanoseconds(DeleteRepeat.initialDelay))
      while !Task.isCancelled {
        let stage = DeleteRepeat.stage(elapsed: Date().timeIntervalSince(started))
        guard stage != .waiting else { break }
        if stage != lastStage {
          lastStage = stage
          onStageChange()
        }
        self.didRepeat = true
        switch stage {
        case .characters, .fastCharacters: onCharacter()
        case .words: onWord()
        case .waiting: break
        }
        try? await Task.sleep(nanoseconds: Self.nanoseconds(DeleteRepeat.interval(for: stage)))
      }
    }
  }

  func cancel() {
    self.task?.cancel()
    self.task = nil
  }

  private var task: Task<Void, Never>?

  private static func nanoseconds(_ seconds: TimeInterval) -> UInt64 {
    UInt64(max(seconds, 0) * 1_000_000_000)
  }
}
