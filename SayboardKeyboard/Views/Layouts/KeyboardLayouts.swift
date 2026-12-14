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
  /// 1.28.0 adds آ under ا and ة under ه (the Egyptian ه/ة swap he
  /// reaches for constantly) — taps are unchanged, holds gain.
  static let arabicLongPressVariants: [String: String] = [
    "ي": "ئ",
    "ل": "لا",
    "ا": "آ",
    "ه": "ة",
  ]

  /// Long-press on the number row gives the Arabic-Indic digit
  /// (1.28.0): tap for 1, hold for ١. His dictation keeps western
  /// digits by his setting; typing gains the choice per digit.
  static let numberLongPressVariants: [String: String] = [
    "1": "١", "2": "٢", "3": "٣", "4": "٤", "5": "٥",
    "6": "٦", "7": "٧", "8": "٨", "9": "٩", "0": "٠",
  ]

  static let englishRows = [
    ["q", "w", "e", "r", "t", "y", "u", "i", "o", "p"],
    ["a", "s", "d", "f", "g", "h", "j", "k", "l"],
    ["z", "x", "c", "v", "b", "n", "m"],
  ]

  static let arabicPunctuationRows = [
    ["،", "؛", "؟", "!", "٪", "(", ")", "[", "]", "{", "}"],
    ["-", "_", "=", "+", "/", "\\", "|", "~", "«", "»", "…"],
    ["@", "#", "$", "&", "*", "\"", "'", ":", ";", "<", ">"],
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
