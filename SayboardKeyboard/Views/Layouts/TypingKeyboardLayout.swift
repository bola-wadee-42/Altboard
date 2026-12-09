import SwiftUI
import UIKit

/// A typing keyboard in the shape Bola asked for, modelled on his Gboard reference screenshot:
/// dark rounded keys with wide spacing, a frequently-used emoji strip over a toolbar, a number
/// row, letter rows in the language he is writing, and a bottom row with the ؟123 key, a wide
/// spacebar that names the language and switches it when swiped, a period key and a big blue
/// circular return key. 1.23.0: no globe key (he switches language by swiping the spacebar)
/// and no bottom emoji/comma key — emoji lives in one place only, the toolbar button and the
/// strip above it. There is deliberately no GIF button anywhere — he said he does not want one.
///
/// While dictating, the whole keyboard gives way to a recording panel with only three things:
/// a level meter, a big ✓ that stops and inserts, and an ✗ that discards. No transcribed text
/// and no status sentence is ever drawn inside the keyboard.
struct TypingKeyboardLayout: View {

  let proxy: KeyboardProxy

  @ObservedObject var keyboardState: KeyboardState

  var body: some View {
    GeometryReader { geo in
      Group {
        if self.keyboardState.isRecording || self.keyboardState.isProcessing {
          self.recordingPanel
        } else {
          VStack(spacing: Self.spacing) {
            self.emojiStrip(width: geo.size.width)
            self.toolbar(width: geo.size.width)
            if self.keyboardState.showClipboardHistory {
              self.clipboardPanel(width: geo.size.width)
            } else if self.keyboardState.showLLMActions {
              self.llmPanel(width: geo.size.width)
            } else if self.keyboardState.showEmojiPanel {
              self.emojiPanel(width: geo.size.width)
            } else if self.keyboardState.showSnippetPanel {
              self.snippetPanel(width: geo.size.width)
            } else {
              self.numberRow(width: geo.size.width)
              self.letterRows(width: geo.size.width)
            }
            self.bottomRow(width: geo.size.width)
          }
          .padding(.top, 6.kbScaled)
        }
      }
      .frame(maxHeight: .infinity, alignment: .top)
      .onAppear {
        // Capture whatever he copied since the keyboard was last open (text and images).
        if self.keyboardState.hasFullAccess {
          KeyboardClipboard.refresh(into: self.keyboardState)
        }
      }
    }
  }

  @State private var clipboardHint: String?

  private static var spacing: CGFloat { 6.kbScaled }
  private static var keyGap: CGFloat { 6.kbScaled }
  private static var stripHeight: CGFloat { 32.kbScaled }
  private static var toolbarHeight: CGFloat { 45.kbScaled }
  private static var numberRowHeight: CGFloat { 42.kbScaled }
  private static var rowHeight: CGFloat { 44.kbScaled }
  private static var bottomRowHeight: CGFloat { 48.kbScaled }
  /// Number row + three letter rows + the gaps between them, so panels take the same space
  /// and the keyboard never jumps in height when one opens.
  private static var panelHeight: CGFloat {
    Self.numberRowHeight + 3 * Self.rowHeight + 3 * Self.spacing
  }

  private var keyFill: Color { Color(.typingKeyBackground) }
  private var keyPressedFill: Color { Color(.typingKeyPressedBackground) }
  private var functionFill: Color { Color(.typingFunctionKeyBackground) }

  private var language: TypingLanguage { self.keyboardState.typingLanguage }

  private func keyWidth(count: Int, width: CGFloat) -> CGFloat {
    let gaps = CGFloat(max(count - 1, 0)) * Self.keyGap
    return max((width - gaps - 2 * 3.kbScaled) / CGFloat(max(count, 1)), 20.kbScaled)
  }

  private func letterKey(_ letter: String, width: CGFloat) -> some View {
    let variant = self.language == .arabic ? KeyboardLayouts.arabicLongPressVariants[letter] : nil
    return KeyButton(
      content: .symbol(self.display(letter), fontSize: 20.kbScaled),
      fixedWidth: width,
      firesHaptic: true,
      fillColor: self.keyFill,
      pressedFillColor: self.keyPressedFill,
      keyHeight: Self.rowHeight,
    ) {
      self.proxy.insertText(self.display(letter))
    }
    .onLongPressGesture(minimumDuration: 0.4) {
      // Gboard-style variants: ئ hides under ي and لا under ل.
      if let variant { self.proxy.insertText(variant) }
    }
  }

  private func display(_ letter: String) -> String {
    guard self.language == .english, self.keyboardState.isShifted else { return letter }
    return letter.uppercased()
  }

  // MARK: - Emoji strip

  /// The emojis he reaches for, one tap away above the toolbar, as in the reference screenshot.
  private func emojiStrip(width _: CGFloat) -> some View {
    ScrollView(.horizontal, showsIndicators: false) {
      HStack(spacing: 2.kbScaled) {
        ForEach(KeyboardLayouts.frequentEmoji, id: \.self) { emoji in
          Button {
            self.proxy.insertText(emoji)
          } label: {
            Text(verbatim: emoji)
              .font(.system(size: 22.kbScaled))
              .frame(width: 38.kbScaled, height: Self.stripHeight)
          }
          .buttonStyle(.plain)
        }
      }
      .padding(.horizontal, 3.kbScaled)
    }
    .frame(height: Self.stripHeight)
  }

  // MARK: - Toolbar

  private func toolbar(width _: CGFloat) -> some View {
    HStack(spacing: Self.keyGap) {
      KeyButton(
        content: .systemImage("face.smiling"),
        fixedWidth: 40.kbScaled,
        fillOnPress: true,
        firesHaptic: false,
        fillColor: self.functionFill,
        pressedFillColor: self.keyPressedFill,
        keyHeight: Self.toolbarHeight,
      ) {
        self.toggleEmojiPanel()
      }
      if self.keyboardState.hasFullAccess {
        KeyButton(
          content: .systemImage("doc.on.clipboard"),
          fixedWidth: 40.kbScaled,
          fillOnPress: true,
          firesHaptic: false,
          fillColor: self.functionFill,
          pressedFillColor: self.keyPressedFill,
          keyHeight: Self.toolbarHeight,
        ) {
          KeyboardClipboard.refresh(into: self.keyboardState)
          self.keyboardState.showLLMActions = false
          self.keyboardState.showEmojiPanel = false
          self.keyboardState.showSnippetPanel = false
          self.keyboardState.showLLMActions = false
          self.keyboardState.showClipboardHistory.toggle()
        }
      }
      KeyButton(
        content: .systemImage("text.bubble"),
        fixedWidth: 40.kbScaled,
        fillOnPress: true,
        firesHaptic: false,
        fillColor: self.functionFill,
        pressedFillColor: self.keyPressedFill,
        keyHeight: Self.toolbarHeight,
      ) {
        self.toggleSnippetPanel()
      }
      KeyButton(
        content: .systemImage("text.viewfinder"),
        fixedWidth: 40.kbScaled,
        fillOnPress: true,
        firesHaptic: false,
        fillColor: self.functionFill,
        pressedFillColor: self.keyPressedFill,
        keyHeight: Self.toolbarHeight,
      ) {
        // A keyboard extension has no camera, so scanning routes through the app —
        // exactly like dictation does. The app opens on its Scan Text screen and the
        // recognised text comes back through the same bridge dictation uses.
        if let url = DeepLink.scanURL { self.proxy.openURL(url) }
      }
      if self.keyboardState.llmEnabled, self.keyboardState.hasUsableLLMModel {
        KeyButton(
          content: .systemImage("sparkles"),
          fixedWidth: 40.kbScaled,
          fillOnPress: true,
          firesHaptic: false,
          fillColor: self.functionFill,
          pressedFillColor: self.keyPressedFill,
          keyHeight: Self.toolbarHeight,
        ) {
          self.keyboardState.showEmojiPanel = false
          self.keyboardState.showSnippetPanel = false
          self.keyboardState.showClipboardHistory = false
          self.keyboardState.showLLMActions.toggle()
        }
      }
      KeyButton(
        content: .systemImage("gearshape"),
        fixedWidth: 40.kbScaled,
        fillOnPress: true,
        firesHaptic: false,
        fillColor: self.functionFill,
        pressedFillColor: self.keyPressedFill,
        keyHeight: Self.toolbarHeight,
      ) {
        if let url = DeepLink.settingsURL { self.proxy.openURL(url) }
      }
      Spacer(minLength: 0)
      self.micKey
      KeyButton(
        content: .systemImage("delete.left"),
        fixedWidth: 46.kbScaled,
        fillOnPress: true,
        fillColor: self.functionFill,
        pressedFillColor: self.keyPressedFill,
        keyHeight: Self.toolbarHeight,
      ) {
        self.proxy.deleteBackward()
      }
    }
  }

  /// The real mic: it knows when there is no live session yet and opens the app for it, instead of
  /// posting a request the app has nothing to answer.
  private var micKey: some View {
    MicButtonWithPulse(
      sizing: .extended(width: 52.kbScaled),
      proxy: self.proxy,
      reservesPulseSpace: false,
      buttonFill: self.functionFill,
      keyboardState: self.keyboardState,
    )
  }

  private func toggleEmojiPanel() {
    self.keyboardState.showEmojiPanel.toggle()
    if self.keyboardState.showEmojiPanel {
      self.keyboardState.showSnippetPanel = false
      self.keyboardState.showClipboardHistory = false
      self.keyboardState.showLLMActions = false
    }
  }

  private func toggleSnippetPanel() {
    self.keyboardState.showSnippetPanel.toggle()
    if self.keyboardState.showSnippetPanel {
      self.keyboardState.showEmojiPanel = false
      self.keyboardState.showClipboardHistory = false
      self.keyboardState.showLLMActions = false
    }
  }

  // MARK: - Key rows

  private func numberRow(width: CGFloat) -> some View {
    let keys = KeyboardLayouts.numberRow
    let keyW = self.keyWidth(count: keys.count, width: width)
    return HStack(spacing: Self.keyGap) {
      ForEach(keys, id: \.self) { key in
        KeyButton(
          content: .symbol(key, fontSize: 19.kbScaled),
          fixedWidth: keyW,
          fillColor: self.keyFill,
          pressedFillColor: self.keyPressedFill,
          keyHeight: Self.numberRowHeight,
        ) {
          self.proxy.insertText(key)
        }
      }
    }
  }

  private func letterRows(width: CGFloat) -> some View {
    let rows = KeyboardLayouts.rows(
      for: self.language,
      punctuation: self.keyboardState.typingPunctuation,
    )
    return VStack(spacing: Self.spacing) {
      ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
        let isLast = index == rows.count - 1
        let showsShift = isLast && self.language == .english && !self.keyboardState.typingPunctuation
        // Only the last row carries extra keys (shift/delete). Earlier rows must NOT
        // reserve that width: in 1.22.0 they did, and the reserved-but-empty space is
        // exactly the blank gap Bola saw beside the first row. Rows now stretch the
        // full width, edge to edge like Gboard.
        let extrasWidth = isLast ? (showsShift ? 44.kbScaled + Self.keyGap : 0) + 44.kbScaled + Self.keyGap : 0
        let keyW = max(
          (width - extrasWidth - CGFloat(row.count - 1) * Self.keyGap - 6.kbScaled) / CGFloat(max(row.count, 1)),
          20.kbScaled,
        )
        HStack(spacing: Self.keyGap) {
          if showsShift { self.shiftKey }
          ForEach(row, id: \.self) { key in
            self.letterKey(key, width: keyW)
          }
          if isLast {
            KeyButton(
              content: .systemImage("delete.left"),
              fixedWidth: 44.kbScaled,
              fillOnPress: true,
              fillColor: self.functionFill,
              pressedFillColor: self.keyPressedFill,
              keyHeight: Self.rowHeight,
            ) {
              self.proxy.deleteBackward()
            }
          }
        }
      }
    }
  }

  private var shiftKey: some View {
    KeyButton(
      content: .systemImage(self.keyboardState.isShifted ? "shift.fill" : "shift"),
      fixedWidth: 44.kbScaled,
      fillOnPress: true,
      firesHaptic: false,
      fillColor: self.functionFill,
      pressedFillColor: self.keyPressedFill,
      keyHeight: Self.rowHeight,
    ) {
      self.keyboardState.isShifted.toggle()
    }
  }

  // MARK: - Panels

  private func emojiPanel(width _: CGFloat) -> some View {
    ScrollView {
      LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Self.keyGap), count: 8), spacing: Self.keyGap) {
        ForEach(KeyboardLayouts.emoji, id: \.self) { emoji in
          Button {
            self.proxy.insertText(emoji)
          } label: {
            Text(verbatim: emoji)
              .font(.system(size: 24.kbScaled))
              .frame(maxWidth: .infinity)
              .frame(height: 36.kbScaled)
          }
          .buttonStyle(.plain)
        }
      }
      .padding(.horizontal, 3.kbScaled)
    }
    .frame(height: Self.panelHeight)
  }

  private var snippets: [Snippet] {
    let settings = SharedSettings()
    settings.synchronize()
    return settings.snippets.filter(\.isEnabled)
  }

  private func snippetPanel(width _: CGFloat) -> some View {
    Group {
      if self.snippets.isEmpty {
        VStack(spacing: 6.kbScaled) {
          Image(systemName: "text.bubble")
            .font(.system(size: 22.kbScaled))
            .foregroundStyle(.secondary)
          Text("No snippets yet. Add them in the Altboard app under Settings, then Text, then Snippets.")
            .font(.system(size: 13.kbScaled))
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 24.kbScaled)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
      } else {
        ScrollView {
          LazyVStack(spacing: Self.keyGap) {
            ForEach(self.snippets) { snippet in
              Button {
                self.keyboardState.showSnippetPanel = false
                self.proxy.insertText(snippet.replacement)
              } label: {
                HStack(spacing: 10.kbScaled) {
                  VStack(alignment: .leading, spacing: 2.kbScaled) {
                    Text(verbatim: snippet.trigger)
                      .font(.system(size: 15.kbScaled, weight: .semibold))
                      .foregroundStyle(.primary)
                    Text(verbatim: snippet.replacement)
                      .font(.system(size: 13.kbScaled))
                      .foregroundStyle(.secondary)
                      .lineLimit(1)
                  }
                  Spacer(minLength: 0)
                }
                .padding(.horizontal, 12.kbScaled)
                .frame(maxWidth: .infinity)
                .frame(height: 52.kbScaled)
                .background {
                  RoundedRectangle(cornerRadius: 10.kbScaled, style: .continuous)
                    .fill(self.keyFill)
                }
              }
              .buttonStyle(.plain)
            }
          }
          .padding(.horizontal, 3.kbScaled)
        }
      }
    }
    .frame(height: Self.panelHeight)
  }


  // MARK: - LLM panel

  /// The Qwen trial surface: actions for the text before the cursor, plus undo/redo of the
  /// last AI rewrite. Only reachable when he has downloaded Qwen 3 0.6B in the app and
  /// turned AI Text Processing on — nothing here downloads or loads anything by itself.
  private func llmPanel(width _: CGFloat) -> some View {
    VStack(spacing: 10.kbScaled) {
      if self.keyboardState.isLLMProcessing {
        ProgressView()
          .controlSize(.large)
        Text("Qwen is working on your text…")
          .font(.system(size: 13.kbScaled))
          .foregroundStyle(.secondary)
      } else {
        LLMActionBar(
          onSelectAction: { action, promptId in
            self.keyboardState.showLLMActions = false
            self.proxy.requestLLMProcessing(action, promptId)
          },
          keyboardState: self.keyboardState,
        )
        if self.keyboardState.hasLLMHistory {
          HStack(spacing: 24.kbScaled) {
            Button {
              self.proxy.undoLLM()
            } label: {
              Image(systemName: "arrow.uturn.backward")
                .font(.system(size: 17.kbScaled))
            }
            .disabled(!self.keyboardState.canUndoLLM)
            Button {
              self.proxy.redoLLM()
            } label: {
              Image(systemName: "arrow.uturn.forward")
                .font(.system(size: 17.kbScaled))
            }
            .disabled(!self.keyboardState.canRedoLLM)
          }
          .buttonStyle(.plain)
        }
        if let error = self.keyboardState.llmError {
          Text(error.message)
            .font(.system(size: 13.kbScaled))
            .foregroundStyle(.secondary)
        }
      }
      Spacer(minLength: 0)
    }
    .padding(.top, 8.kbScaled)
    .frame(height: Self.panelHeight)
  }

  // MARK: - Clipboard panel

  /// His saved clipboard: everything copied while the keyboard is in use, newest first.
  /// Pinned items (📌) stay forever; unpinned history trims itself at 50. Tapping a text
  /// item types it; tapping an image puts it back on the system clipboard — a keyboard
  /// cannot insert an image into a text field — and says so.
  private func clipboardPanel(width _: CGFloat) -> some View {
    Group {
      if self.keyboardState.clipboardEntries.isEmpty {
        VStack(spacing: 6.kbScaled) {
          Image(systemName: "doc.on.clipboard")
            .font(.system(size: 22.kbScaled))
            .foregroundStyle(.secondary)
          Text("Nothing saved yet. Copy any text or screenshot while this keyboard is open and it will be kept here.")
            .font(.system(size: 13.kbScaled))
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 24.kbScaled)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
      } else {
        VStack(spacing: Self.keyGap) {
          if let hint = self.clipboardHint {
            Text(verbatim: hint)
              .font(.system(size: 13.kbScaled, weight: .medium))
              .foregroundStyle(.secondary)
              .frame(maxWidth: .infinity)
          }
          ScrollView {
            LazyVStack(spacing: Self.keyGap) {
              ForEach(self.keyboardState.clipboardEntries) { item in
                self.clipboardRow(item)
              }
            }
            .padding(.horizontal, 3.kbScaled)
          }
        }
      }
    }
    .frame(height: Self.panelHeight)
  }

  private func clipboardRow(_ item: ClipboardItem) -> some View {
    HStack(spacing: 10.kbScaled) {
      Button {
        self.selectClipboardItem(item)
      } label: {
        HStack(spacing: 10.kbScaled) {
          if item.kind == .image {
            if let data = ClipboardHistory.imageData(for: item), let image = UIImage(data: data) {
              Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: 40.kbScaled, height: 40.kbScaled)
                .clipShape(RoundedRectangle(cornerRadius: 6.kbScaled, style: .continuous))
            } else {
              Image(systemName: "photo")
                .font(.system(size: 18.kbScaled))
            }
            Text("Image")
              .font(.system(size: 14.kbScaled))
              .foregroundStyle(.primary)
          } else {
            Text(verbatim: item.text ?? "")
              .font(.system(size: 14.kbScaled))
              .foregroundStyle(.primary)
              .lineLimit(2)
              .multilineTextAlignment(.leading)
          }
          Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)

      Button {
        ClipboardHistory.setPinned(!item.isPinned, id: item.id)
        KeyboardClipboard.refresh(into: self.keyboardState)
      } label: {
        Image(systemName: item.isPinned ? "pin.fill" : "pin")
          .font(.system(size: 15.kbScaled))
          .foregroundStyle(item.isPinned ? Color.accentColor : .secondary)
          .frame(width: 30.kbScaled, height: 30.kbScaled)
      }
      .buttonStyle(.plain)

      Button {
        ClipboardHistory.delete(id: item.id)
        KeyboardClipboard.refresh(into: self.keyboardState)
      } label: {
        Image(systemName: "trash")
          .font(.system(size: 15.kbScaled))
          .foregroundStyle(.secondary)
          .frame(width: 30.kbScaled, height: 30.kbScaled)
      }
      .buttonStyle(.plain)
    }
    .padding(.horizontal, 10.kbScaled)
    .frame(maxWidth: .infinity)
    .frame(minHeight: 52.kbScaled)
    .background {
      RoundedRectangle(cornerRadius: 10.kbScaled, style: .continuous)
        .fill(self.keyFill)
    }
  }

  private func selectClipboardItem(_ item: ClipboardItem) {
    switch item.kind {
    case .text:
      self.keyboardState.showClipboardHistory = false
      if let text = item.text { self.proxy.insertText(text) }
    case .image:
      if let data = ClipboardHistory.imageData(for: item), let image = UIImage(data: data) {
        UIPasteboard.general.image = image
        self.clipboardHint = String(localized: "Image copied — now paste it where you want it.")
      }
    }
  }

  // MARK: - Bottom row

  private func bottomRow(width _: CGFloat) -> some View {
    HStack(spacing: Self.keyGap) {
      KeyButton(
        content: .symbol(
          self.keyboardState.typingPunctuation
            ? "ABC"
            : (self.language == .arabic ? "؟123" : "?123"),
          fontSize: 15.kbScaled,
        ),
        fixedWidth: 54.kbScaled,
        fillOnPress: true,
        firesHaptic: false,
        fillColor: self.functionFill,
        pressedFillColor: self.keyPressedFill,
        keyHeight: Self.bottomRowHeight,
      ) {
        self.keyboardState.typingPunctuation.toggle()
      }

      SpaceBarKey(
        useCustomSpaceBar: false,
        onSpace: { self.proxy.insertSpace() },
        onCursorMove: { self.proxy.adjustTextPosition($0) },
        languageLabel: self.language.spacebarLabel,
        onSwitchLanguage: {
          let next = self.language.next
          self.keyboardState.typingLanguage = next
          SharedSettings().typingLanguage = next
        },
        fillColor: self.keyFill,
        pressedFillColor: self.keyPressedFill,
        barHeight: Self.bottomRowHeight,
      )

      KeyButton(
        content: .symbol(".", fontSize: 20.kbScaled),
        fixedWidth: 42.kbScaled,
        fillColor: self.functionFill,
        pressedFillColor: self.keyPressedFill,
        keyHeight: Self.bottomRowHeight,
      ) {
        self.proxy.insertText(".")
      }

      self.returnKey
    }
  }

  /// The big blue circular return key from the reference screenshot.
  private var returnKey: some View {
    Button {
      self.proxy.insertText("\n")
    } label: {
      Image(systemName: "return")
        .font(.system(size: 20.kbScaled, weight: .semibold))
        .foregroundStyle(.white)
        .frame(width: Self.bottomRowHeight, height: Self.bottomRowHeight)
        .background {
          Circle().fill(Color(.typingReturnKeyBackground))
        }
    }
    .buttonStyle(.plain)
  }

  // MARK: - Recording panel

  /// Shown instead of the keys while dictating: a level meter and exactly two decisions.
  /// ✓ stops and inserts the text; ✗ throws the recording away. Nothing else is drawn —
  /// in particular not the words being recognised, which he asked to keep out of the keyboard.
  private var recordingPanel: some View {
    VStack(spacing: 26.kbScaled) {
      Spacer(minLength: 0)
      if self.keyboardState.isProcessing {
        ProgressView()
          .controlSize(.large)
          .frame(height: 44.kbScaled)
      } else {
        WaveformBars(level: self.keyboardState.audioLevel, scale: 1.4)
          .frame(height: 44.kbScaled)
      }
      HStack(spacing: 48.kbScaled) {
        Button {
          self.proxy.cancelDictation()
        } label: {
          Image(systemName: "xmark")
            .font(.system(size: 22.kbScaled, weight: .semibold))
            .foregroundStyle(.primary)
            .frame(width: 58.kbScaled, height: 58.kbScaled)
            .background {
              Circle().fill(self.functionFill)
            }
        }
        .buttonStyle(.plain)

        Button {
          self.proxy.stopDictation()
        } label: {
          Image(systemName: "checkmark")
            .font(.system(size: 30.kbScaled, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 74.kbScaled, height: 74.kbScaled)
            .background {
              Circle().fill(Color(.typingReturnKeyBackground))
            }
        }
        .buttonStyle(.plain)
      }
      .allowsHitTesting(!self.keyboardState.isProcessing)
      Spacer(minLength: 0)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}
