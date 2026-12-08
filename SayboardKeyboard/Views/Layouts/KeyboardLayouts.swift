import Foundation

/// Key rows for the typing keyboard. Letters follow the standard iOS layouts so the positions match
/// what his fingers already know from the system keyboard.
enum KeyboardLayouts {

  static let numberRow = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"]

  static let arabicRows = [
    ["ض", "ص", "ث", "ق", "ف", "غ", "ع", "ه", "خ", "ح", "ج", "د"],
    ["ش", "س", "ي", "ب", "ل", "ا", "ت", "ن", "م", "ك", "ط"],
    ["ذ", "ئ", "ء", "ؤ", "ر", "لا", "ى", "ة", "و", "ز", "ظ"],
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
