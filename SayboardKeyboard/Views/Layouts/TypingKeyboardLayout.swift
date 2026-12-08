import SwiftUI

/// A typing keyboard: number row, letter rows in the language he is writing, a toolbar with emoji,
/// clipboard, mic and delete, and a spacebar that switches language when swiped sideways.
struct TypingKeyboardLayout: View {

  let proxy: KeyboardProxy

  @ObservedObject var keyboardState: KeyboardState

  var body: some View {
    GeometryReader { geo in
      VStack(spacing: Self.spacing) {
        self.toolbar(width: geo.size.width)
        if self.keyboardState.showEmojiPanel {
          self.emojiPanel(width: geo.size.width)
        } else {
          self.numberRow(width: geo.size.width)
          self.letterRows(width: geo.size.width)
        }
        self.bottomRow(width: geo.size.width)
      }
      .padding(.top, 6.kbScaled)
      .frame(maxHeight: .infinity, alignment: .top)
      .overlay(alignment: .top) {
        if let outcome = self.keyboardState.dictationOutcome {
          DictationOutcomeLabel(outcome: outcome) {
            self.keyboardState.dictationOutcome = nil
          }
        }
      }
    }
  }

  private static var spacing: CGFloat { 5.kbScaled }
  private static var rowHeight: CGFloat { 40.kbScaled }
  private static var keyGap: CGFloat { 4.kbScaled }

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
    ) {
      self.proxy.insertText(self.display(letter))
    }
    .frame(height: Self.rowHeight)
  }

  private func display(_ letter: String) -> String {
    guard self.language == .english, self.keyboardState.isShifted else { return letter }
    return letter.uppercased()
  }

  // MARK: - Rows

  private func toolbar(width: CGFloat) -> some View {
    HStack(spacing: Self.keyGap) {
      KeyButton(content: .systemImage("face.smiling"), fixedWidth: 40.kbScaled, fillOnPress: true, firesHaptic: false) {
        self.keyboardState.showEmojiPanel.toggle()
      }
      if self.keyboardState.hasFullAccess {
        KeyButton(content: .systemImage("doc.on.clipboard"), fixedWidth: 40.kbScaled, fillOnPress: true, firesHaptic: false) {
          KeyboardClipboard.refresh(into: self.keyboardState)
          self.keyboardState.showLLMActions = false
          self.keyboardState.showClipboardHistory.toggle()
        }
      }
      KeyButton(content: .systemImage("gearshape"), fixedWidth: 40.kbScaled, fillOnPress: true, firesHaptic: false) {
        if let url = DeepLink.settingsURL { self.proxy.openURL(url) }
      }
      Spacer(minLength: 0)
      self.micKey
      KeyButton(content: .systemImage("delete.left"), fixedWidth: 46.kbScaled, fillOnPress: true) {
        self.proxy.deleteBackward()
      }
    }
    .frame(height: Self.rowHeight)
  }

  private var micKey: some View {
    KeyButton(
      content: .systemImage(self.keyboardState.isRecording ? "stop.circle.fill" : "mic.fill"),
      fixedWidth: 52.kbScaled,
      shape: .pill,
      fillOnPress: true,
    ) {
      if self.keyboardState.isRecording {
        self.proxy.stopDictation()
      } else {
        self.proxy.startDictation()
      }
    }
    .tint(self.keyboardState.isRecording ? .red : .primary)
    .disabled(!self.keyboardState.hasUsableModel)
  }

  private func numberRow(width: CGFloat) -> some View {
    let keys = KeyboardLayouts.numberRow
    let keyW = self.keyWidth(count: keys.count, width: width)
    return HStack(spacing: Self.keyGap) {
      ForEach(keys, id: \.self) { key in
        KeyButton(content: .symbol(key, fontSize: 19.kbScaled), fixedWidth: keyW) {
          self.proxy.insertText(key)
        }
        .frame(height: Self.rowHeight)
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
        let extrasWidth = (showsShift ? 44.kbScaled + Self.keyGap : 0) + 40.kbScaled + Self.keyGap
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
            KeyButton(content: .systemImage("delete.left"), fixedWidth: 40.kbScaled, fillOnPress: true) {
              self.proxy.deleteBackward()
            }
            .frame(height: Self.rowHeight)
          }
        }
        .frame(height: Self.rowHeight)
      }
    }
  }

  private var shiftKey: some View {
    KeyButton(
      content: .systemImage(self.keyboardState.isShifted ? "shift.fill" : "shift"),
      fixedWidth: 44.kbScaled,
      fillOnPress: true,
      firesHaptic: false,
    ) {
      self.keyboardState.isShifted.toggle()
    }
    .frame(height: Self.rowHeight)
  }

  private func emojiPanel(width: CGFloat) -> some View {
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
    .frame(height: 130.kbScaled)
  }

  private func bottomRow(width: CGFloat) -> some View {
    HStack(spacing: Self.keyGap) {
      KeyButton(
        content: .symbol(self.keyboardState.typingPunctuation ? "ABC" : "?123", fontSize: 16.kbScaled),
        fixedWidth: 52.kbScaled,
        fillOnPress: true,
        firesHaptic: false,
      ) {
        self.keyboardState.typingPunctuation.toggle()
      }
      .frame(height: Self.rowHeight)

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
      )

      KeyButton(content: .systemImage("return"), fixedWidth: 62.kbScaled, fillOnPress: true, firesHaptic: false) {
        self.proxy.insertText("\n")
      }
      .frame(height: Self.rowHeight)

      if self.keyboardState.showsGlobeButton {
        GlobeKey(fixedWidth: 40.kbScaled)
          .frame(height: Self.rowHeight)
      }
    }
  }
}
