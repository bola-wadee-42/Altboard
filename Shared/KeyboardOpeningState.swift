import Foundation

/// What the keyboard opens on, every time (1.28.0, Bola's report
/// 2026-12-14): the Arabic letters layout — never the emoji page,
/// clipboard, snippets or tools panel he happened to leave open, and
/// never the punctuation page. Panels open only from their buttons.
/// The extension process (and its state) survives between appearances,
/// so without an explicit reset the last panel he used greeted him on
/// the next open, which read as "it lands on emoji first".
struct KeyboardOpeningState: Equatable {
  var typingLanguage: TypingLanguage
  var typingPunctuation: Bool
  var showEmojiPanel: Bool
  var showClipboardHistory: Bool
  var showSnippetPanel: Bool
  var showToolsPanel: Bool
  var shiftState: ShiftState

  static let initial = KeyboardOpeningState(
    typingLanguage: .arabic,
    typingPunctuation: false,
    showEmojiPanel: false,
    showClipboardHistory: false,
    showSnippetPanel: false,
    showToolsPanel: false,
    shiftState: .off,
  )
}
