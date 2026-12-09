
import SwiftUI

struct DictationOutcomeLabel: View {

  let outcome: DictationOutcome
  let onDismiss: () -> Void

  var body: some View {
    self.labelText
      .multilineTextAlignment(.center)
      .fixedSize(horizontal: false, vertical: true)
      .font(.subheadline.weight(.semibold))
      .foregroundStyle(.secondary)
      .padding(.horizontal, 12.kbScaled)
      .padding(.top, 4.kbScaled)
      .padding(.bottom, 8.kbScaled)
      .task(id: self.outcome) {
        try? await Task.sleep(for: Self.visibleDuration)
        guard !Task.isCancelled else { return }
        self.onDismiss()
      }
  }

  private static let visibleDuration = Duration.seconds(4)

  private var labelText: Text {
    let text = self.message
    guard self.outcome == .engineFailed else { return text }
    return Text(verbatim: "\u{26A0}\u{FE0F} ") + text
  }

  private var message: Text {
    switch self.outcome {
    case .noSpeech:
      return Text("No speech recognized. Try speaking again")
    case .engineFailed:
      let error = (SharedSettings().lastDictationError ?? "").lowercased()
      if error.contains("not enough free memory") {
        return Text("Not enough memory for this model. Pick a smaller one in BolaBoard")
      }
      if error.contains("whisper load failed") {
        return Text("This model did not load. Re-download it in BolaBoard")
      }
      return Text("Dictation failed. Try a different speech model in BolaBoard")
    }
  }
}
