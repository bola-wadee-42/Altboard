import Foundation

/// Long-press variants for Arabic letter keys, Gboard-style: ئ under
/// ي, لا under ل, آ under ا and ة under ه (1.28.0). The number row
/// deliberately has NO variants — Bola does not want Arabic-Indic
/// digits (١٢٣) on long-press there (1.29.0, removing the 1.28.0
/// addition). Pure and in Shared so the map is pinned by tests.
enum KeyboardLongPressVariants {

  static let arabic: [String: String] = [
    "ي": "ئ",
    "ل": "لا",
    "ا": "آ",
    "ه": "ة",
  ]
}
