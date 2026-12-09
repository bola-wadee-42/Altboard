import SwiftUI
import UIKit

/// Records the current clipboard on demand and hands the list to the keyboard. Reading the
/// pasteboard needs Full Access, so the caller only offers this when it is granted.
enum KeyboardClipboard {

  @MainActor
  static func refresh(into state: KeyboardState) {
    if state.hasFullAccess {
      let pasteboard = UIPasteboard.general
      if let text = pasteboard.string {
        ClipboardHistory.record(text)
      }
      // Screenshots and copied photos land here too: a keyboard cannot watch the
      // pasteboard in the background, so capture happens whenever the keyboard is
      // opened or the clipboard button is tapped.
      if pasteboard.hasImages, let image = pasteboard.image, let data = image.pngData() {
        ClipboardHistory.recordImage(data: data)
      }
    }
    state.clipboardItems = ClipboardHistory.items()
    state.clipboardEntries = ClipboardHistory.entries()
  }

  @MainActor
  static func clear(into state: KeyboardState) {
    ClipboardHistory.clear()
    state.clipboardItems = []
    state.clipboardEntries = []
  }
}

struct ClipboardBar: View {

  @ObservedObject var keyboardState: KeyboardState

  let onSelect: (String) -> Void

  var body: some View {
    ScrollView(.horizontal, showsIndicators: false) {
      HStack(spacing: 6.kbScaled) {
        if self.keyboardState.clipboardItems.isEmpty {
          Text("Nothing copied yet")
            .lineLimit(1)
            .font(.system(size: 14.kbScaled, weight: .medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 12.kbScaled)
            .frame(height: 34.kbScaled)
        } else {
          ForEach(self.keyboardState.clipboardItems.indices, id: \.self) { index in
            let item = self.keyboardState.clipboardItems[index]
            ClipboardChip(label: Self.preview(item)) {
              self.onSelect(item)
            }
          }
          ClipboardChip(label: "Clear") {
            KeyboardClipboard.clear(into: self.keyboardState)
          }
        }
      }
      .padding(.horizontal, 4.kbScaled)
    }
    .mask {
      HStack(spacing: 0) {
        LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing)
          .frame(width: 24.kbScaled)
        Color.black
        LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
          .frame(width: 24.kbScaled)
      }
    }
    .onAppear { UIScrollView.appearance().delaysContentTouches = false }
  }

  private static func preview(_ text: String) -> String {
    let flattened = text
      .replacingOccurrences(of: "\n", with: " ")
      .trimmingCharacters(in: .whitespacesAndNewlines)
    guard flattened.count > 28 else { return flattened }
    return String(flattened.prefix(28)) + "\u{2026}"
  }
}

private struct ClipboardChip: View {

  let label: String
  let action: () -> Void

  var body: some View {
    Button(action: self.action) {
      Text(verbatim: self.label)
        .lineLimit(1)
        .font(.system(size: 14.kbScaled, weight: .medium))
        .padding(.horizontal, 12.kbScaled)
    }
    .buttonStyle(ClipboardChipStyle())
  }
}

private struct ClipboardChipStyle: ButtonStyle {

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .foregroundStyle(.primary)
      .frame(height: 34.kbScaled)
      .background {
        RoundedRectangle(cornerRadius: 8.5.kbScaled, style: .continuous)
          .fill(Color(configuration.isPressed ? .keyPressedBackground : .keyBackground))
          .keyPressTransition(isPressed: configuration.isPressed)
      }
  }
}
