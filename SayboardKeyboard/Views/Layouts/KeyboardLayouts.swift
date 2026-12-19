import Foundation

/// Key rows for the typing keyboard. Letters follow the standard iOS layouts so the positions match
/// what his fingers already know from the system keyboard.
enum KeyboardLayouts {

  static let numberRow = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"]

  /// Bola's Android (Gboard) order, copied from the screenshot of his own phone:
  /// row 1 ض ص ث ق ف غ ع ه خ ح ج, row 2 ط ك م ن ت ا ل ب ي س ش, row 3 د ظ ز و ة ى ر ؤ ء ذ
  /// (read right-to-left; the arrays here are in visual left-to-right order, as the
  /// HStack lays them out). د moved down to row 3; the standalone ئ and لا keys are
  /// gone — ئ is on long-press of ي and لا on long-press of ل, like Gboard.
  static let arabicRows = [
    ["ض", "ص", "ث", "ق", "ف", "غ", "ع", "ه", "خ", "ح", "ج"],
    ["ش", "س", "ي", "ب", "ل", "ا", "ت", "ن", "م", "ك", "ط"],
    ["ذ", "ء", "ؤ", "ر", "ى", "ة", "و", "ز", "ظ", "د"],
  ]

  /// Long-press variants for Arabic letter keys, Gboard-style.
  static let arabicLongPressVariants: [String: String] = [
    "ي": "ئ",
    "ل": "لا",
  ]

  static let englishRows = [
    ["q", "w", "e", "r", "t", "y", "u", "i", "o", "p"],
    ["a", "s", "d", "f", "g", "h", "j", "k", "l"],
    ["z", "x", "c", "v", "b", "n", "m"],
  ]

  /// Gboard arrangement from Bola's Android screenshot (1.30.1): number row on
  /// top (always shown), then @ # $ _ & - + ( ) /, then =\< , " ' : ؛ ! ؟ with
  /// delete at the end of that row's line, bottom أبج ، ؟123 space . return.
  /// Third row keeps the remaining symbols so nothing he had is lost.
  static let arabicPunctuationRows = [
    ["@", "#", "$", "_", "&", "-", "+", "(", ")", "/"],
    ["=\\<", ",", "\"", "'", ":", "؛", "!", "؟"],
  ]

  /// Second symbols page behind the =\< key, so no symbol he had is lost.
  static let arabicMoreSymbolsRows = [
    ["٪", "%", "*", "~", "^", "`", "|", "\\", "[", "]"],
    ["؟123", "{", "}", "«", "»", "…", ";", "<", ">"],
  ]

  static let englishPunctuationRows = [
    ["-", "_", "=", "+", "(", ")", "[", "]", "{", "}", "…"],
    ["!", "?", "@", "#", "$", "%", "&", "*", "/", "\\", "|"],
    ["\"", "'", ":", ";", "<", ">", "~", "^", "`", "€", "£"],
  ]

  static func rows(for language: TypingLanguage, punctuation: Bool) -> [[String]] {
    switch (language, punctuation) {
    case (.arabic, false): self.arabicRows
    case (.english, false): self.englishRows
    case (.arabic, true): self.arabicPunctuationRows
    case (.english, true): self.englishPunctuationRows
    }
  }

  /// The ones that live on the strip above the toolbar, reachable without opening any panel.
  static let frequentEmoji: [String] = [
    "😂", "❤️", "😊", "👍", "🙏", "🔥", "😍", "🤣", "😅", "🥰",
    "🌹", "☕", "✅", "😎", "🤲", "💯", "🎉", "😴", "🤔", "👏",
  ]

  /// A short list he can reach in one tap. Not the system picker: iOS does not let a third-party
  /// keyboard open the system emoji keyboard, so this is our own panel.
  static let emoji: [String] = [
    "😀", "😂", "🤣", "😊", "😍", "🥰", "😘", "😎", "🤔", "😅",
    "🙏", "👍", "👎", "👌", "✌️", "🤝", "💪", "👏", "🙌", "🤲",
    "❤️", "🧡", "💛", "💚", "💙", "💜", "🖤", "🤍", "💔", "💯",
    "🔥", "✨", "🎉", "🎊", "🌹", "🌺", "🌸", "☀️", "🌙", "⭐",
    "😢", "😭", "😡", "😱", "😴", "🤒", "🤕", "🥳", "😇", "🤗",
    "☕", "🍵", "🍽️", "🎂", "🍰", "🍫", "🍎", "🍌", "🥤", "💧",
    "🚗", "✈️", "🏠", "📱", "💻", "⌚", "📷", "🎵", "📚", "✍️",
    "✅", "❌", "⚠️", "❓", "❗", "➡️", "⬅️", "⬆️", "⬇️", "🔄",
  ]
}
