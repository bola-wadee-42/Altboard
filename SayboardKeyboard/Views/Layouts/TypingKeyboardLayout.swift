import SwiftUI

/// A typing keyboard in the shape Bola asked for, modelled on his Gboard reference screenshot:
/// dark rounded keys with wide spacing, a frequently-used emoji strip over a toolbar, a number
/// row, letter rows in the language he is writing, and a bottom row with the ؟123 key, an
/// emoji/comma key, the globe, a wide spacebar that names the language and switches it when
/// swiped, a period key and a big blue circular return key. There is deliberately no GIF
/// button anywhere — he said he does not want one.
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
            if self.keyboardState.showEmojiPanel {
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
    }
  }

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
    KeyButton(
      content: .symbol(self.display(letter), fontSize: 20.kbScaled),
      fixedWidth: width,
      firesHaptic: true,
      fillColor: self.keyFill,
      pressedFillColor: self.keyPressedFill,
      keyHeight: Self.rowHeight,
    ) {
      self.proxy.insertText(self.display(letter))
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
    }
  }

  private func toggleSnippetPanel() {
    self.keyboardState.showSnippetPanel.toggle()
    if self.keyboardState.showSnippetPanel {
      self.keyboardState.showEmojiPanel = false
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
        let extrasWidth = (showsShift ? 44.kbScaled + Self.keyGap : 0) + 44.kbScaled + Self.keyGap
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

      self.emojiCommaKey

      if self.keyboardState.showsGlobeButton {
        GlobeKey(fixedWidth: 42.kbScaled, fillColor: self.functionFill, keyHeight: Self.bottomRowHeight)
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

  /// Tap types the comma for the current language; a long press opens the emoji panel.
  /// This is the combined key in the bottom-left of the reference screenshot.
  private var emojiCommaKey: some View {
    HStack(spacing: 1.kbScaled) {
      Image(systemName: "face.smiling")
        .font(.system(size: 15.kbScaled))
      Text(verbatim: self.language == .arabic ? "،" : ",")
        .font(.system(size: 16.kbScaled, weight: .medium))
    }
    .foregroundStyle(.primary)
    .frame(width: 46.kbScaled, height: Self.bottomRowHeight)
    .background {
      RoundedRectangle(cornerRadius: 10.kbScaled, style: .continuous)
        .fill(self.functionFill)
    }
    .contentShape(Rectangle())
    .onTapGesture {
      self.proxy.insertText(self.language == .arabic ? "،" : ",")
    }
    .onLongPressGesture(minimumDuration: 0.35) {
      self.toggleEmojiPanel()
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
