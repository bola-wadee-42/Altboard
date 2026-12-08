import Foundation

enum KeyboardKind: String, CaseIterable, Sendable {
  case standard
  case extended
  case typing

  var displayNameKey: String {
    switch self {
    case .standard: "Standard"
    case .extended: "Extended"
    case .typing: "Typing"
    }
  }
}
