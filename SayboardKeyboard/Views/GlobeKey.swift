import SwiftUI

struct GlobeKey: View {

  let fixedWidth: CGFloat
  /// Theme overrides (typing keyboard). Nil keeps the standard keyboard colours.
  var fillColor: Color?
  var keyHeight: CGFloat?

  var body: some View {
    Image(systemName: "globe")
      .font(.system(size: 18.kbScaled))
      .foregroundStyle(.primary)
      .frame(width: self.fixedWidth, height: self.keyHeight ?? 45.kbScaled)
      .background {
        RoundedRectangle(cornerRadius: 8.5.kbScaled, style: .continuous)
          .fill(self.fillColor ?? Color(.keyBackground))
      }
      .overlay {
        NextKeyboardButton()
      }
  }
}
