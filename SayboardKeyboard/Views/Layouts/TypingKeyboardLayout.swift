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
/// 1.24.0: the toolbar keeps only three things — a tools (grid) button, the dictation mic
/// and delete. Everything else (emoji, clipboard, snippets, scan, settings, and the new
/// in-keyboard size control) lives in a tools panel the grid button opens, because Bola
/// said there were too many buttons in his face. The Qwen/✨ button is gone with the LLM
/// stack itself. Every row now shares ONE horizontal edge inset, applied once to the
/// whole column: in 1.23.0 the old toolbar's fixed buttons summed to 380 pt on a 375 pt
/// phone and clipped at both ends, while the bottom row used no inset at all and its
/// edge keys sat flush against the screen — together that read as the whole keyboard
/// being shifted sideways.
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
          self.typingColumn(width: geo.size.width)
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

  /// The typing column. One inset for every row, applied once here; rows lay out
  /// against contentWidth so their key math matches the padded reality exactly.
  private func typingColumn(width: CGFloat) -> some View {
    let contentWidth = width - 2 * Self.edgeInset
    return VStack(spacing: Self.spacing) {
      self.stripArea
      self.toolbar
      if self.keyboardState.showClipboardHistory {
        self.clipboardPanel
      } else if self.keyboardState.showToolsPanel {
        self.toolsPanel
      } else if self.keyboardState.showEmojiPanel {
        self.emojiPanel
      } else if self.keyboardState.showSnippetPanel {
        self.snippetPanel
      } else {
        self.numberRow(width: contentWidth)
        self.letterRows(width: contentWidth)
      }
      self.bottomRow
    }
    .padding(.top, 6.kbScaled)
    .padding(.horizontal, Self.edgeInset)
  }

  @State private var clipboardHint: String?

  /// The single side inset every row shares (see the header comment).
  private static var edgeInset: CGFloat { 3.kbScaled }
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
    return max((width - gaps) / CGFloat(max(count, 1)), 20.kbScaled)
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
      self.typeKey(self.display(letter))
    }
    .onLongPressGesture(minimumDuration: 0.4) {
      // Gboard-style variants: ئ hides under ي and لا under ل.
      if let variant {
        self.proxy.insertText(variant)
        self.refreshSuggestions()
      }
    }
  }

  /// One typed key (a letter, or a punctuation-page key). Sentence punctuation
  /// ends the current word, so it goes through the word commit first — that is
  /// the only door autocorrect and word learning ever walk through, and it is
  /// only ever opened by typing, never by dictation.
  private func typeKey(_ text: String) {
    if text.count == 1, Self.wordEndingPunctuation.contains(text) {
      self.commitCurrentWord(separator: text)
      self.proxy.insertText(text)
    } else {
      self.proxy.insertText(text)
    }
    self.refreshSuggestions()
  }

  private static let wordEndingPunctuation: Set<String> = [
    ".", ",", "،", "؟", "?", "!", ":", "؛", ";",
  ]

  private func display(_ letter: String) -> String {
    guard self.language == .english, self.keyboardState.isShifted else { return letter }
    return letter.uppercased()
  }

  // MARK: - Strip area: suggestions while typing, emoji otherwise

  /// The strip above the toolbar is contextual (1.25.0): while he is in the
  /// middle of a word it carries the suggestion bar; the rest of the time it
  /// is the frequent-emoji strip it has always been. Same height either way,
  /// so the keyboard never jumps.
  @ViewBuilder
  private var stripArea: some View {
    if self.shouldShowSuggestions {
      self.suggestionBar
    } else {
      self.emojiStrip
    }
  }

  private var shouldShowSuggestions: Bool {
    self.keyboardState.suggestionBarEnabled
      && !self.keyboardState.currentSuggestions.isEmpty
      && !self.keyboardState.showToolsPanel
      && !self.keyboardState.showEmojiPanel
      && !self.keyboardState.showSnippetPanel
      && !self.keyboardState.showClipboardHistory
  }

  private var suggestionBar: some View {
    HStack(spacing: 0) {
      ForEach(Array(self.keyboardState.currentSuggestions.enumerated()), id: \.offset) { index, item in
        if index > 0 {
          Divider()
            .frame(height: 18.kbScaled)
        }
        Button {
          self.tapSuggestion(item)
        } label: {
          Text(verbatim: item)
            .font(.system(
              size: 16.kbScaled,
              weight: item == self.keyboardState.currentWord ? .regular : .semibold,
            ))
            .foregroundStyle(item == self.keyboardState.currentWord ? .secondary : .primary)
            .lineLimit(1)
            .frame(maxWidth: .infinity)
            .frame(height: Self.stripHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
      }
    }
    .frame(height: Self.stripHeight)
  }

  // MARK: - Emoji strip

  /// The emojis he reaches for, one tap away above the toolbar, as in the reference screenshot.
  private var emojiStrip: some View {
    ScrollView(.horizontal, showsIndicators: false) {
      HStack(spacing: 2.kbScaled) {
        ForEach(KeyboardLayouts.frequentEmoji, id: \.self) { emoji in
          Button {
            self.proxy.insertText(emoji)
            self.refreshSuggestions()
          } label: {
            Text(verbatim: emoji)
              .font(.system(size: 22.kbScaled))
              .frame(width: 38.kbScaled, height: Self.stripHeight)
          }
          .buttonStyle(.plain)
        }
      }
    }
    .frame(height: Self.stripHeight)
  }

  // MARK: - Suggestions & autocorrect plumbing

  /// Recompute the bar for the word now in front of the caret. Called from key
  /// handlers only (never from a view body), and writes state only when it
  /// actually changed, so fast typing does not pay for redundant renders.
  private func refreshSuggestions() {
    let state = self.keyboardState
    guard state.suggestionBarEnabled, !self.proxy.autocorrectSuppressed() else {
      if !state.currentSuggestions.isEmpty { state.currentSuggestions = [] }
      if !state.currentWord.isEmpty { state.currentWord = "" }
      return
    }
    let word = SuggestionEngine.currentWord(in: self.proxy.textBeforeInput())
    if state.currentWord != word { state.currentWord = word }
    guard word.count >= 2 else {
      if !state.currentSuggestions.isEmpty { state.currentSuggestions = [] }
      return
    }
    var items = Array(state.suggestionEngine.suggestions(for: word).prefix(3))
    // When the word is unknown and the bar is offering to change it, his own
    // word sits in the bar too: tapping it keeps the word and teaches it.
    if !items.isEmpty, !state.suggestionEngine.isKnown(word), !items.contains(word) {
      if items.count >= 3 { items.removeLast() }
      items.insert(word, at: min(1, items.count))
    }
    if state.currentSuggestions != items { state.currentSuggestions = items }
  }

  /// A word just ended (space, sentence punctuation, return). This is the one
  /// moment autocorrect may act: replace the word with the single clear
  /// correction, if there is one — and remember the swap so an immediate
  /// backspace puts his own word back. Otherwise an unknown word is counted
  /// toward his personal dictionary.
  private func commitCurrentWord(separator: String) {
    let state = self.keyboardState
    let word = SuggestionEngine.currentWord(in: self.proxy.textBeforeInput())
    guard word.count >= 2 else { return }
    if
      state.autocorrectEnabled,
      !self.proxy.autocorrectSuppressed(),
      let correction = state.suggestionEngine.autocorrect(for: word)
    {
      self.proxy.replaceTextBeforeInput(word.count, correction)
      state.pendingAutocorrect = (original: word, replacement: correction, separator: separator)
    } else if !state.suggestionEngine.isKnown(word) {
      state.suggestionEngine.learned.recordUse(of: word)
    }
  }

  private func tapSuggestion(_ item: String) {
    let state = self.keyboardState
    let word = state.currentWord
    guard !word.isEmpty else { return }
    if item == word {
      // "Keep my word": teach it on the spot and move on.
      state.suggestionEngine.learned.learnImmediately(word)
      self.proxy.insertSpace()
    } else {
      self.proxy.replaceTextBeforeInput(word.count, item)
      self.proxy.insertSpace()
    }
    state.pendingAutocorrect = nil
    self.refreshSuggestions()
  }

  /// One delete, from a tap or one character-stage tick of a hold. A delete
  /// that lands immediately after an autocorrection (verified against the
  /// document itself) undoes the correction instead — and teaches the word,
  /// so it is never "corrected" again.
  private func handleDeleteCharacter() {
    let state = self.keyboardState
    if
      let pending = state.pendingAutocorrect,
      let context = self.proxy.textBeforeInput(),
      context.hasSuffix(pending.replacement + pending.separator)
    {
      self.proxy.replaceTextBeforeInput(
        pending.replacement.count + pending.separator.count,
        pending.original,
      )
      state.suggestionEngine.learned.learnImmediately(pending.original)
      state.pendingAutocorrect = nil
    } else {
      state.pendingAutocorrect = nil
      self.proxy.deleteBackward()
    }
  }

  // MARK: - Toolbar

  /// Only three things stay in his face: the tools button, the mic (the app's primary
  /// action) and delete. The 1.23.0 toolbar carried eight fixed-width buttons summing
  /// to 380 pt on a 375 pt phone, so it clipped at both ends.
  private var toolbar: some View {
    HStack(spacing: Self.keyGap) {
      KeyButton(
        content: .systemImage("square.grid.2x2"),
        fixedWidth: 40.kbScaled,
        fillOnPress: true,
        firesHaptic: false,
        fillColor: self.functionFill,
        pressedFillColor: self.keyPressedFill,
        keyHeight: Self.toolbarHeight,
      ) {
        self.toggleToolsPanel()
      }
      // 1.30.1: Bola asked for emoji and clipboard outside, one tap away,
      // not buried in the tools grid.
      KeyButton(
        content: .systemImage("face.smiling"),
        fixedWidth: 40.kbScaled,
        fillOnPress: true,
        firesHaptic: false,
        fillColor: self.functionFill,
        pressedFillColor: self.keyPressedFill,
        keyHeight: Self.toolbarHeight,
      ) {
        self.openFromTools(.emoji)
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
          self.openFromTools(.clipboard)
        }
      }
      Spacer(minLength: 0)
      self.micKey
      DeleteKeyButton(
        fixedWidth: 46.kbScaled,
        fillColor: self.functionFill,
        pressedFillColor: self.keyPressedFill,
        keyHeight: Self.toolbarHeight,
        onDeleteCharacter: { self.handleDeleteCharacter() },
        onDeleteWord: { self.proxy.deletePreviousWord() },
        onPressEnded: { self.refreshSuggestions() },
      )
    }
    // 1.30.1: swipe/drag down on the toolbar dismisses the keyboard so he
    // can see the screen. Simultaneous + a clear downward threshold, so
    // taps, typing and long-presses are untouched.
    .simultaneousGesture(
      DragGesture(minimumDistance: 30)
        .onEnded { value in
          if value.translation.height > 60,
             value.translation.height > abs(value.translation.width) * 1.5
          {
            self.proxy.dismissKeyboard()
          }
        }
    )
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

  // MARK: - Panel switching

  private func closeAllPanels() {
    self.keyboardState.showToolsPanel = false
    self.keyboardState.showEmojiPanel = false
    self.keyboardState.showSnippetPanel = false
    self.keyboardState.showClipboardHistory = false
  }

  private func toggleToolsPanel() {
    let willShow = !self.keyboardState.showToolsPanel
    self.closeAllPanels()
    self.keyboardState.showToolsPanel = willShow
  }

  /// Choosing a destination in the tools grid swaps the tools panel for that panel,
  /// exactly where the tools panel was — the keyboard never changes height.
  private func openFromTools(_ panel: Panel) {
    let wasShowing = switch panel {
    case .emoji: self.keyboardState.showEmojiPanel
    case .snippets: self.keyboardState.showSnippetPanel
    case .clipboard: self.keyboardState.showClipboardHistory
    }
    self.closeAllPanels()
    if wasShowing { return }
    switch panel {
    case .emoji: self.keyboardState.showEmojiPanel = true
    case .snippets: self.keyboardState.showSnippetPanel = true
    case .clipboard:
      KeyboardClipboard.refresh(into: self.keyboardState)
      self.keyboardState.showClipboardHistory = true
    }
  }

  private enum Panel {
    case emoji
    case snippets
    case clipboard
  }

  // MARK: - Tools panel

  /// Everything the old toolbar exposed, behind the one grid button — same key
  /// styling, same panel space as the emoji/snippets panels. The size tile cycles
  /// the same presets the app's Settings → Keyboard picker writes (Compact 0.85 →
  /// Standard 1.0 → Large 1.15 → Extra Large 1.3), through the same App Group
  /// setting, and re-applies the height immediately.
  private var toolsPanel: some View {
    // The tiles share the panel height with one small credit line at the bottom —
    // his signature, the same one the app's About section carries.
    let gridHeight = Self.panelHeight - Self.keyGap - Self.creditHeight
    return VStack(spacing: Self.keyGap) {
      LazyVGrid(
        columns: Array(repeating: GridItem(.flexible(), spacing: Self.keyGap), count: 3),
        spacing: Self.keyGap,
      ) {
        self.toolTile(icon: "face.smiling", label: "Emoji", tileHeight: (gridHeight - Self.keyGap) / 2) {
          self.openFromTools(.emoji)
        }
        if self.keyboardState.hasFullAccess {
          self.toolTile(icon: "doc.on.clipboard", label: "Clipboard", tileHeight: (gridHeight - Self.keyGap) / 2) {
            self.openFromTools(.clipboard)
          }
        }
        self.toolTile(icon: "text.bubble", label: "Snippets", tileHeight: (gridHeight - Self.keyGap) / 2) {
          self.openFromTools(.snippets)
        }
        self.toolTile(icon: "text.viewfinder", label: "Scan Text", tileHeight: (gridHeight - Self.keyGap) / 2) {
          self.closeAllPanels()
          // A keyboard extension has no camera, so scanning routes through the app —
          // exactly like dictation does. The app opens on its Scan Text screen and the
          // recognised text comes back through the same bridge dictation uses.
          if let url = DeepLink.scanURL { self.proxy.openURL(url) }
        }
        self.toolTile(icon: "gearshape", label: "Settings", tileHeight: (gridHeight - Self.keyGap) / 2) {
          self.closeAllPanels()
          if let url = DeepLink.settingsURL { self.proxy.openURL(url) }
        }
        self.toolTile(
          icon: "arrow.up.left.and.arrow.down.right",
          label: "Size",
          detail: Self.sizePresetName(for: self.keyboardState.keyboardSizeScale),
          tileHeight: (gridHeight - Self.keyGap) / 2,
        ) {
          self.cycleKeyboardSize()
        }
      }
      .frame(height: gridHeight, alignment: .top)

      Text(verbatim: "BolaBoard · by Bola Wadee")
        .font(.system(size: 10.5.kbScaled))
        .foregroundStyle(.secondary)
        .frame(height: Self.creditHeight)
    }
    .frame(height: Self.panelHeight, alignment: .top)
  }

  /// Height of the signature line under the tools grid.
  private static var creditHeight: CGFloat { 14.kbScaled }

  private func toolTile(
    icon: String,
    label: String,
    detail: String? = nil,
    tileHeight: CGFloat,
    action: @escaping () -> Void,
  ) -> some View {
    Button(action: action) {
      VStack(spacing: 4.kbScaled) {
        Image(systemName: icon)
          .font(.system(size: 21.kbScaled))
        Text(label)
          .font(.system(size: 12.kbScaled, weight: .medium))
          .lineLimit(1)
        if let detail {
          Text(detail)
            .font(.system(size: 11.kbScaled))
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
      }
      .foregroundStyle(.primary)
      .frame(maxWidth: .infinity)
      .frame(height: tileHeight)
      .background {
        RoundedRectangle(cornerRadius: 10.kbScaled, style: .continuous)
          .fill(self.keyFill)
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
  }

  // MARK: - Keyboard size control

  /// The same presets, in the same order, as the app's Settings → Keyboard picker.
  private static let sizePresets: [(scale: Double, name: String)] = [
    (0.85, "Compact"),
    (1.0, "Standard"),
    (1.15, "Large"),
    (1.3, "Extra Large"),
  ]

  private static func sizePresetName(for scale: Double) -> String {
    Self.sizePresets.first { abs($0.scale - scale) < 0.01 }?.name ?? "Standard"
  }

  private func cycleKeyboardSize() {
    let current = Self.sizePresets.firstIndex {
      abs($0.scale - self.keyboardState.keyboardSizeScale) < 0.01
    } ?? 1
    let next = Self.sizePresets[(current + 1) % Self.sizePresets.count]
    // Same App Group setting the app-side picker writes, so the two stay in sync.
    let settings = SharedSettings()
    settings.keyboardSizeScale = next.scale
    settings.synchronize()
    KeyboardMetrics.refreshScale()
    // Publishing the new scale re-renders the layout at the new size; the proxy
    // call re-applies the view controller's height constraint to match, live.
    self.keyboardState.keyboardSizeScale = next.scale
    self.proxy.keyboardSizeChanged()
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
          self.refreshSuggestions()
        }
      }
    }
  }

  @State private var showMoreSymbols = false

  private func letterRows(width: CGFloat) -> some View {
    if self.language == .arabic, self.keyboardState.typingPunctuation {
      return AnyView(self.arabicSymbolsRows(width: width))
    }
    let rows = KeyboardLayouts.rows(
      for: self.language,
      punctuation: self.keyboardState.typingPunctuation,
    )
    return AnyView(VStack(spacing: Self.spacing) {
      ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
        let isLast = index == rows.count - 1
        let showsShift = isLast && self.language == .english && !self.keyboardState.typingPunctuation
        // Only the last row carries extra keys (shift/delete). Earlier rows must NOT
        // reserve that width: in 1.22.0 they did, and the reserved-but-empty space is
        // exactly the blank gap Bola saw beside the first row.
        let extrasWidth = isLast ? (showsShift ? 44.kbScaled + Self.keyGap : 0) + 44.kbScaled + Self.keyGap : 0
        let keyW = max(
          (width - extrasWidth - CGFloat(row.count - 1) * Self.keyGap) / CGFloat(max(row.count, 1)),
          20.kbScaled,
        )
        HStack(spacing: Self.keyGap) {
          if showsShift { self.shiftKey }
          ForEach(row, id: \.self) { key in
            self.letterKey(key, width: keyW)
          }
          if isLast {
            DeleteKeyButton(
              fixedWidth: 44.kbScaled,
              fillColor: self.functionFill,
              pressedFillColor: self.keyPressedFill,
              keyHeight: Self.rowHeight,
              onDeleteCharacter: { self.handleDeleteCharacter() },
              onDeleteWord: { self.proxy.deletePreviousWord() },
              onPressEnded: { self.refreshSuggestions() },
            )
          }
        }
      }
    })
  }

  /// Gboard symbols page (1.30.1): two tall rows under the number row, delete
  /// at the end of the second row, =\< opens the remaining symbols.
  private func arabicSymbolsRows(width: CGFloat) -> some View {
    let rows = self.showMoreSymbols
      ? KeyboardLayouts.arabicMoreSymbolsRows
      : KeyboardLayouts.arabicPunctuationRows
    let tallHeight = (3 * Self.rowHeight + Self.spacing) / 2
    return VStack(spacing: Self.spacing) {
      ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
        let isLast = index == rows.count - 1
        let extrasWidth = isLast ? 44.kbScaled + Self.keyGap : 0
        let keyW = max(
          (width - extrasWidth - CGFloat(row.count - 1) * Self.keyGap) / CGFloat(max(row.count, 1)),
          20.kbScaled,
        )
        HStack(spacing: Self.keyGap) {
          ForEach(row, id: \.self) { key in
            if key == "=\\<" || key == "؟123" {
              KeyButton(
                content: .symbol(key, fontSize: 15.kbScaled),
                fixedWidth: keyW,
                fillOnPress: true,
                firesHaptic: false,
                fillColor: self.functionFill,
                pressedFillColor: self.keyPressedFill,
                keyHeight: tallHeight,
              ) {
                self.showMoreSymbols.toggle()
              }
            } else {
              KeyButton(
                content: .symbol(key, fontSize: 20.kbScaled),
                fixedWidth: keyW,
                fillColor: self.keyFill,
                pressedFillColor: self.keyPressedFill,
                keyHeight: tallHeight,
              ) {
                self.typeKey(key)
              }
            }
          }
          if isLast {
            DeleteKeyButton(
              fixedWidth: 44.kbScaled,
              fillColor: self.functionFill,
              pressedFillColor: self.keyPressedFill,
              keyHeight: tallHeight,
              onDeleteCharacter: { self.handleDeleteCharacter() },
              onDeleteWord: { self.proxy.deletePreviousWord() },
              onPressEnded: { self.refreshSuggestions() },
            )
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

  private var emojiPanel: some View {
    ScrollView {
      LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Self.keyGap), count: 8), spacing: Self.keyGap) {
        ForEach(KeyboardLayouts.emoji, id: \.self) { emoji in
          Button {
            self.proxy.insertText(emoji)
            self.refreshSuggestions()
          } label: {
            Text(verbatim: emoji)
              .font(.system(size: 24.kbScaled))
              .frame(maxWidth: .infinity)
              .frame(height: 36.kbScaled)
          }
          .buttonStyle(.plain)
        }
      }
    }
    .frame(height: Self.panelHeight)
  }

  private var snippetPanel: some View {
    Group {
      if self.keyboardState.snippets.isEmpty {
        VStack(spacing: 6.kbScaled) {
          Image(systemName: "text.bubble")
            .font(.system(size: 22.kbScaled))
            .foregroundStyle(.secondary)
          Text("No snippets yet. Add them in the BolaBoard app under Settings, then Text, then Snippets.")
            .font(.system(size: 13.kbScaled))
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 24.kbScaled)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
      } else {
        ScrollView {
          LazyVStack(spacing: Self.keyGap) {
            ForEach(self.keyboardState.snippets) { snippet in
              Button {
                self.keyboardState.showSnippetPanel = false
                self.proxy.insertText(snippet.replacement)
                self.refreshSuggestions()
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
        }
      }
    }
    .frame(height: Self.panelHeight)
  }

  // MARK: - Clipboard panel

  /// His saved clipboard: everything copied while the keyboard is in use, newest first.
  /// Pinned items (📌) stay forever; unpinned history trims itself at 50. Tapping a text
  /// item types it; tapping an image puts it back on the system clipboard — a keyboard
  /// cannot insert an image into a text field — and says so.
  private var clipboardPanel: some View {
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
        KeyboardClipboard.refresh(into: self.keyboardState, force: true)
      } label: {
        Image(systemName: item.isPinned ? "pin.fill" : "pin")
          .font(.system(size: 15.kbScaled))
          .foregroundStyle(item.isPinned ? Color.accentColor : .secondary)
          .frame(width: 30.kbScaled, height: 30.kbScaled)
      }
      .buttonStyle(.plain)

      Button {
        ClipboardHistory.delete(id: item.id)
        KeyboardClipboard.refresh(into: self.keyboardState, force: true)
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
      if let text = item.text {
        self.proxy.insertText(text)
        self.refreshSuggestions()
      }
    case .image:
      if let data = ClipboardHistory.imageData(for: item), let image = UIImage(data: data) {
        UIPasteboard.general.image = image
        self.clipboardHint = String(localized: "Image copied — now paste it where you want it.")
      }
    }
  }

  // MARK: - Bottom row

  private var bottomRow: some View {
    HStack(spacing: Self.keyGap) {
      KeyButton(
        content: .symbol(
          self.keyboardState.typingPunctuation
            ? (self.language == .arabic ? "أبج" : "ABC")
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
        self.showMoreSymbols = false
      }

      if self.language == .arabic, self.keyboardState.typingPunctuation {
        KeyButton(
          content: .symbol("،", fontSize: 20.kbScaled),
          fixedWidth: 42.kbScaled,
          fillColor: self.functionFill,
          pressedFillColor: self.keyPressedFill,
          keyHeight: Self.bottomRowHeight,
        ) {
          self.typeKey("،")
        }
      }

      SpaceBarKey(
        useCustomSpaceBar: false,
        onSpace: {
          self.commitCurrentWord(separator: " ")
          self.proxy.insertSpace()
          self.refreshSuggestions()
        },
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
        self.commitCurrentWord(separator: ".")
        self.proxy.insertText(".")
        self.refreshSuggestions()
      }

      self.returnKey
    }
  }

  /// The big blue circular return key from the reference screenshot.
  private var returnKey: some View {
    Button {
      self.commitCurrentWord(separator: "\n")
      self.proxy.insertText("\n")
      self.refreshSuggestions()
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
