import SwiftUI

struct DictationOutcomeLabel: View {

  let outcome: DictationOutcome
  /// Compact rendering for the typing layout's strip slot (B5): same
  /// height as the suggestion/emoji strip, so the keyboard never
  /// jumps when a message appears in Bola's default layout.
  var compact = false
  let onDismiss: () -> Void

  var body: some View {
    self.labelText
      .multilineTextAlignment(.center)
      .fixedSize(horizontal: false, vertical: true)
      .lineLimit(self.compact ? 2 : nil)
      .minimumScaleFactor(self.compact ? 0.8 : 1)
      .font(.subheadline.weight(.semibold))
      .foregroundStyle(.secondary)
      .padding(.horizontal, 12.kbScaled)
      .padding(.top, self.compact ? 0 : 4.kbScaled)
      .padding(.bottom, self.compact ? 0 : 8.kbScaled)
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
    // In-keyboard experiment (1.29.0): Egyptian Arabic, verbatim —
    // these are for Bola, not for the string catalog.
    case .inKeyboardCaptureFailed:
      return Text(verbatim: "الكيبورد معرفش يفتح المايك — دوس تاني وهيفتح التطبيق")
    case .inKeyboardMicPermissionNeeded:
      return Text(verbatim: "المايك مش مسموح — اسمح بيه لـ BolaBoard من الإعدادات")
    case .inKeyboardInterruptedInserted:
      return Text(verbatim: "التسجيل وقف بدري — اللي اتقال اتكتب")
    case .inKeyboardInterruptedEmpty:
      return Text(verbatim: "التسجيل وقف بدري ومفيش كلام اتكتب")
    case .inKeyboardFieldChangedSaved:
      return Text(verbatim: "المكان اتغير فمكتبتش هنا — النص محفوظ في سجل التطبيق")
    case .inKeyboardFieldChangedNotSaved:
      return Text(verbatim: "المكان اتغير والنص متكتبش — جرّب تاني")
    case .inKeyboardAutoStopped:
      return Text(verbatim: "وصلنا لخمس دقايق فوقفنا وكتبنا اللي اتقال")
    case .inKeyboardCrashLatched:
      return Text(
        verbatim: "الإملاء من جوه الكيبورد اتوقف مؤقتًا — اقفل الخيار وافتحه من الإعدادات عشان تجربه تاني"
      )
    }
  }
}
