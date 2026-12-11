import SwiftUI
import UIKit

/// Records the current clipboard on demand and hands the list to the keyboard. Reading the
/// pasteboard needs Full Access, so the caller only offers this when it is granted.
enum KeyboardClipboard {

  /// Until 1.24.0 this ran the full capture on EVERY keyboard appearance: it
  /// re-encoded whatever image sat on the pasteboard to PNG (megabytes, for a
  /// screenshot) just to discover by hash that it was already saved, and it
  /// decoded/re-encoded the whole history inside record() even when the copied
  /// text had not changed — main-actor work, right in the keyboard's opening
  /// animation. The pasteboard's changeCount now gates the capture: nothing is
  /// read or recorded until the pasteboard actually changes. `force` is for the
  /// panel's own pin/delete actions, which change the history, not the pasteboard.
  @MainActor
  static func refresh(into state: KeyboardState, force: Bool = false) {
    if state.hasFullAccess {
      let pasteboard = UIPasteboard.general
      if force || pasteboard.changeCount != state.lastClipboardChangeCount {
        state.lastClipboardChangeCount = pasteboard.changeCount
        if let text = pasteboard.string {
          ClipboardHistory.record(text)
        }
        // Screenshots and copied photos land here too: a keyboard cannot watch the
        // pasteboard in the background, so capture happens whenever the keyboard is
        // opened or the clipboard button is tapped.
        //
        // 1.26.0: take the pasteboard's encoded bytes as they are. The old
        // path decoded the full image and re-encoded it to PNG on the main
        // actor — for a screenshot that is a multi-megabyte bitmap plus a
        // PNG encode, a visible hang and a memory spike inside the
        // extension's tight jetsam budget, every time he copied a photo and
        // opened the keyboard.
        if pasteboard.hasImages, let data = Self.pasteboardImageData(pasteboard) {
          ClipboardHistory.recordImage(data: data)
        }
      }
    }
    // Reloading is one small JSON decode; publishing only on an actual change
    // keeps it from re-rendering the whole layout on every appearance.
    let entries = ClipboardHistory.entries()
    if entries != state.clipboardEntries {
      state.clipboardEntries = entries
    }
    let items = entries.compactMap { $0.kind == .text ? $0.text : nil }
    if items != state.clipboardItems {
      state.clipboardItems = items
    }
  }

  /// The encoded image bytes already on the pasteboard, in the order he is
  /// most likely to have put them there. Nil when the pasteboard holds an
  /// image in some other representation only — capture then skips it rather
  /// than paying a full decode/re-encode in the extension.
  private static func pasteboardImageData(_ pasteboard: UIPasteboard) -> Data? {
    for type in ["public.png", "public.jpeg", "public.tiff"] {
      if let data = pasteboard.data(forPasteboardType: type), !data.isEmpty {
        return data
      }
    }
    return nil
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
