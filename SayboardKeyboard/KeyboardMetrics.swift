
import UIKit

@MainActor
enum KeyboardMetrics {

  static let baseHeight: CGFloat = 240
  static let baseExtendedHeight: CGFloat = 289.5
  static let baseTypingHeight: CGFloat = 356
  static let baseActionBarExtra: CGFloat = 42

  static let height: CGFloat = UIDevice.current.userInterfaceIdiom == .pad ? 293 : baseHeight

  /// The user's own size choice (app Settings → Keyboard → Keyboard Size, or the
  /// in-keyboard size control), stored in the App Group. 1.0 is the size 1.22.0
  /// shipped with.
  ///
  /// CACHED, and refreshed only when the keyboard appears or the size setting
  /// changes: `kbScaled` is evaluated hundreds of times in a single layout pass,
  /// and until 1.24.0 every single evaluation did a UserDefaults lookup against
  /// the App Group defaults — a real per-keypress cost on the render path.
  static var userScale: CGFloat {
    self.cachedUserScale
  }

  private static var cachedUserScale: CGFloat = 1

  static func refreshScale() {
    let stored = AppGroup.sharedDefaults?.double(forKey: SharedKey.keyboardSizeScale) ?? 0
    guard stored > 0 else {
      self.cachedUserScale = 1
      return
    }
    self.cachedUserScale = CGFloat(min(max(stored, 0.8), 1.4))
  }

  static var scale: CGFloat {
    (height / baseHeight) * userScale
  }

  static var extendedHeight: CGFloat { baseExtendedHeight * scale }

  static var actionBarExtraHeight: CGFloat { baseActionBarExtra * scale }

  static var typingHeight: CGFloat { baseTypingHeight * scale }

  static func totalHeight(actionBarVisible: Bool, kind: KeyboardKind) -> CGFloat {
    let base = switch kind {
    case .extended: self.extendedHeight
    case .typing: self.typingHeight
    case .standard: self.height
    }
    return base + (actionBarVisible ? self.actionBarExtraHeight : 0)
  }
}

extension CGFloat {
  @MainActor
  var kbScaled: CGFloat {
    self * KeyboardMetrics.scale
  }
}

extension Double {
  @MainActor
  var kbScaled: CGFloat {
    CGFloat(self) * KeyboardMetrics.scale
  }
}

extension Int {
  @MainActor
  var kbScaled: CGFloat {
    CGFloat(self) * KeyboardMetrics.scale
  }
}
