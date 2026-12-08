import SwiftUI

struct SpaceBarKey: View {

  let useCustomSpaceBar: Bool
  let onSpace: () -> Void
  let onCursorMove: (Int) -> Void
  var languageLabel: String?
  var onSwitchLanguage: (() -> Void)?
  /// Theme overrides (typing keyboard). Nil keeps the standard keyboard colours.
  var fillColor: Color?
  var pressedFillColor: Color?
  var barHeight: CGFloat?

  var body: some View {
    self.label
      .foregroundStyle(.primary)
      .frame(maxWidth: .infinity)
      .frame(height: self.barHeight ?? 45.kbScaled)
      .background {
        RoundedRectangle(cornerRadius: 8.5.kbScaled, style: .continuous)
          .fill(self.isPressed
            ? (self.pressedFillColor ?? Color(.keyPressedBackground))
            : (self.fillColor ?? Color(.keyBackground)))
          .keyPressTransition(isPressed: self.isPressed)
      }
      .gesture(
        DragGesture(minimumDistance: 0)
          .onChanged { value in
            self.handleDragChanged(value)
          }
          .onEnded { _ in
            self.handleDragEnded()
          }
      )
      .sensoryFeedback(.impact(weight: .light), trigger: self.trackpadActivationCount)
      .gatedSensoryFeedback(.selection, trigger: self.spaceTapCount)
  }

  private static let activationDelay: TimeInterval = 0.3
  private static let pointsPerCharacter: CGFloat = 8
  private static let verticalDeadZone: CGFloat = 50
  private static let minimumHorizontalMovement: CGFloat = 2

  @State private var isPressed = false
  @State private var isTrackpadActive = false
  @State private var pressStartTime: Date?
  @State private var accumulatedOffset: CGFloat = 0
  @State private var lastReportedCharOffset = 0
  @State private var trackpadActivationCount = 0
  @State private var spaceTapCount = 0

  @ViewBuilder
  private var label: some View {
    if let languageLabel {
      Text(verbatim: languageLabel)
        .font(.system(size: 15.kbScaled, weight: .medium))
        .foregroundStyle(.primary)
    } else if self.useCustomSpaceBar {
      SayboardWordmark()
        .fill(.primary)
        .opacity(self.isTrackpadActive ? 0.05 : 0.2)
        .frame(height: 21.36.kbScaled)
    } else {
      Image(systemName: "space")
        .font(.system(size: 22.kbScaled))
        .frame(maxHeight: .infinity, alignment: .bottom)
        .padding(.bottom, 10.kbScaled)
    }
  }

  private static let switchDistance: CGFloat = 55
  private static let switchMaxDuration: TimeInterval = 0.28

  @State private var didSwitchLanguage = false

  private func handleDragChanged(_ value: DragGesture.Value) {
    if self.pressStartTime == nil {
      self.pressStartTime = value.time
      self.isPressed = true
    }

    guard let startTime = self.pressStartTime else { return }
    let elapsed = value.time.timeIntervalSince(startTime)

    if self.isTrackpadActive {
      guard abs(value.translation.height) < Self.verticalDeadZone else { return }

      let totalOffset = value.translation.width / Self.pointsPerCharacter
      let charOffset = Int(totalOffset)
      let delta = charOffset - self.lastReportedCharOffset

      if delta != 0 {
        self.onCursorMove(delta)
        self.lastReportedCharOffset = charOffset
      }
    } else if
      self.onSwitchLanguage != nil,
      elapsed <= Self.switchMaxDuration,
      abs(value.translation.width) > Self.switchDistance
    {
      self.didSwitchLanguage = true
    } else if
      elapsed >= Self.activationDelay,
      abs(value.translation.width) > Self.minimumHorizontalMovement
    {
      self.isTrackpadActive = true
      self.lastReportedCharOffset = 0
      self.trackpadActivationCount += 1
    }
  }

  private func handleDragEnded() {
    if self.didSwitchLanguage {
      self.didSwitchLanguage = false
      self.onSwitchLanguage?()
    } else if !self.isTrackpadActive {
      self.onSpace()
      self.spaceTapCount &+= 1
    }

    self.isPressed = false
    self.isTrackpadActive = false
    self.pressStartTime = nil
    self.accumulatedOffset = 0
    self.lastReportedCharOffset = 0
  }
}
