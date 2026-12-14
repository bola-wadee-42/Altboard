import SwiftUI
import UIKit

/// Records the current clipboard on demand and hands the list to the keyboard. Reading the
/// pasteboard needs Full Access, so the caller only offers this when it is granted.
enum KeyboardClipboard {

  /// Reload the saved history into the keyboard, optionally capturing
  /// the current pasteboard first.
  ///
  /// History of this function, because each version fixed the previous
  /// one's cost: until 1.24.0 capture ran in full on EVERY keyboard
  /// appearance (re-encoding images just to hash-compare them); 1.24.0
  /// gated it on the pasteboard's changeCount; 1.26.0 stopped decoding
  /// and re-encoding images, taking the encoded bytes as they are.
  ///
  /// 1.27.0: capture no longer runs on keyboard appearance by default.
  /// Reading pasteboard content copied from another app makes iOS show
  /// the "Allow Paste" prompt, and Bola saw it again and again just for
  /// opening the keyboard after copying something. Callers now pass
  /// `capturePasteboard` from ClipboardCapturePolicy: true only on his
  /// explicit action (clipboard button / panel open), or on appearance
  /// when he enabled «حفظ الحافظة تلقائيًا» in Settings. Reloading the
  /// history — including after the panel's pin/delete actions, which
  /// used to force a pasteboard re-read and prompt again — never reads
  /// the pasteboard and never prompts. When capture does run, the
  /// detection properties (hasStrings/hasImages) are checked first:
  /// they report what is on the pasteboard without reading it, so they
  /// never prompt; only the actual content read can, in context.
  @MainActor
  static func refresh(into state: KeyboardState, capturePasteboard: Bool) {
    if capturePasteboard, state.hasFullAccess {
      let pasteboard = UIPasteboard.general
      if pasteboard.changeCount != state.lastClipboardChangeCount {
        state.lastClipboardChangeCount = pasteboard.changeCount
        if pasteboard.hasStrings, let text = pasteboard.string {
          ClipboardHistory.record(text)
        }
        // Screenshots and copied photos land here too: a keyboard cannot
        // watch the pasteboard in the background, so capture happens when
        // he opens the clipboard panel (or on appearance, only with
        // auto-capture on). Take the pasteboard's encoded bytes as they
        // are (1.26.0) — decoding and PNG-re-encoding a screenshot on the
        // main actor was a visible hang and a memory spike inside the
        // extension's tight jetsam budget.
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
