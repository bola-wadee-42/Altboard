import Foundation

/// Which letter layout the typing keyboard is showing. Arabic is the default for this user.
enum TypingLanguage: String, CaseIterable, Sendable {
  case arabic
  case english

  var next: TypingLanguage {
    self == .arabic ? .english : .arabic
  }

  var spacebarLabel: String {
    switch self {
    case .arabic: "العربية"
    case .english: "English"
    }
  }
}
