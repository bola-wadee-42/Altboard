import Foundation

enum DictationOutcome: String, Sendable {
  case noSpeech

  case engineFailed

  // In-keyboard dictation experiment (1.29.0). Messages are
  // Egyptian-Arabic verbatim strings in DictationOutcomeLabel; these
  // cases are set locally by the keyboard, never via the app path's
  // shared lastDictationOutcome.
  /// The keyboard could not open the mic; latched, so the next tap
  /// really does open the app path (M7).
  case inKeyboardCaptureFailed
  /// Capture failed while mic permission reads not-granted (M1).
  case inKeyboardMicPermissionNeeded
  /// Recording stopped early; the accumulated text was inserted.
  case inKeyboardInterruptedInserted
  /// Recording stopped early and nothing had been recognised.
  case inKeyboardInterruptedEmpty
  /// The field/host changed before insert; text saved to history (B4).
  case inKeyboardFieldChangedSaved
  /// The field/host changed and retention refused the history save.
  case inKeyboardFieldChangedNotSaved
  /// The experiment's 5-minute cap auto-finished the dictation.
  case inKeyboardAutoStopped
  /// Attach crashed a previous keyboard process; the experiment
  /// auto-disabled itself until the toggle is cycled (B6).
  case inKeyboardCrashLatched
}
