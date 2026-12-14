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
        // Reload the saved history. Capture whatever he copied since the
        // keyboard was last open ONLY if he enabled «حفظ الحافظة
        // تلقائيًا» (1.27.0): reading the pasteboard here is what made
        // iOS show the "Allow Paste" prompt on every keyboard open.
        // With auto-capture off, capture waits until he opens the
        // clipboard panel himself.
        if self.keyboardState.hasFullAccess {
          KeyboardClipboard.refresh(
            into: self.keyboardState,
            capturePasteboard: ClipboardCapturePolicy.shouldCapture(
              autoCaptureEnabled: self.keyboardState.clipboardAutoCaptureEnabled,
              explicitAction: false,
            ),
          )
        }
      }
    }
  }

  /// The typing column. One inset for every row, applied once here; rows lay out
  /// against contentWidth so their key math matches the padded reality exactly.
  private func typingColumn(width: CGFloat) -> some View {
    let contentWidth = width - 2 * Self.edgeInset
    return VStack(spacing: Self.spacing) {
      // Outcome messages render in the strip slot (1.29.0, B5): the
      // typing layout is Bola's default, and dictation outcomes were
      // previously visible only in the standard/extended layouts.
      // Same height as the strip, so the keyboard never jumps.
      if let outcome = self.keyboardState.dictationOutcome {
        DictationOutcomeLabel(outcome: outcome, compact: true) {
          self.keyboardState.dictationOutcome = nil
        }
        .frame(height: 32.kbScaled)
      } else {
        SuggestionStripView(
          proxy: self.proxy,
          keyboardState: self.keyboardState,
          onTapSuggestion: { self.tapSuggestion($0) },
          onEmojiInserted: { self.refreshSuggestions() },
        )
      }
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

  /// A letter (or punctuation-page) key. Types on touch-down (1.27.0):
  /// the character lands the moment his finger touches the key, not
  /// when he lifts it. The Gboard-style long-press variants (ئ under
  /// ي, لا under ل) therefore replace the just-inserted character
  /// instead of inserting instead of it — exactly once, and only if
  /// nothing else was typed in between (see CharacterKeyPress).
  private func letterKey(_ letter: String, width: CGFloat) -> some View {
    let variant = self.language == .arabic ? KeyboardLayouts.arabicLongPressVariants[letter] : nil
    let base = self.display(letter)
    return CharacterKeyButton(
      symbol: base,
      fontSize: 20.kbScaled,
      fixedWidth: width,
      fillColor: self.keyFill,
      pressedFillColor: self.keyPressedFill,
      keyHeight: Self.rowHeight,
      coordinator: self.keyboardState.keyPressCoordinator,
      onInsert: {
        self.typeKey(base)
        // One-shot shift spends itself on this letter (1.28.0);
        // caps lock stays. Arabic never shifts.
        if self.language == .english {
          self.keyboardState.shiftState =
            ShiftLogic.letterTyped(state: self.keyboardState.shiftState)
        }
      },
      onLongPressVariant: variant.map { variant in
        { self.replaceWithVariant(base: base, variant: variant) }
      },
    )
  }

  /// Swap the just-inserted base character for its long-press variant.
  /// The generation check in CharacterKeyPress already proved nothing
  /// else was typed since touch-down; verifying the document suffix
  /// here is the second lock — if the character before the caret is
  /// not the base character, delete nothing.
  private func replaceWithVariant(base: String, variant: String) {
    guard let context = self.proxy.textBeforeInput(), context.hasSuffix(base) else { return }
    self.proxy.deleteBackward()
    self.proxy.insertText(variant)
    self.refreshSuggestions()
  }

  /// Supersede any held character key: after space/return/delete/a
  /// suggestion/emoji/snippet/clipboard insertion, a still-held key's
  /// long-press variant must not replace anything (its character is no
  /// longer the last thing typed).
  private func noteTextChange() {
    self.keyboardState.keyPressCoordinator.nextGeneration()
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

  // MARK: - Suggestions & autocorrect plumbing

  /// Recompute the bar for the word now in front of the caret. Called from key
  /// handlers only (never from a view body), and writes state only when it
  /// actually changed, so fast typing does not pay for redundant renders.
  private func refreshSuggestions() {
    let state = self.keyboardState
    self.updateAutoCapitalization()
    guard state.suggestionBarEnabled, !self.proxy.autocorrectSuppressed() else {
      if !state.suggestionBar.currentSuggestions.isEmpty { state.suggestionBar.currentSuggestions = [] }
      if !state.suggestionBar.currentWord.isEmpty { state.suggestionBar.currentWord = "" }
      return
    }
    let context = self.proxy.textBeforeInput()
    let word = SuggestionEngine.currentWord(in: context)
    if state.suggestionBar.currentWord != word { state.suggestionBar.currentWord = word }
    if word.isEmpty {
      // Between words (1.28.0): offer the words he usually says next,
      // learned from his own typing pairs. No predictions, no bar —
      // the emoji strip keeps its place.
      let predictions = (context?.hasSuffix(" ") == true)
        ? state.suggestionEngine.bigrams.predictions(
          after: SuggestionEngine.previousWord(in: context),
        )
        : []
      if state.suggestionBar.currentSuggestions != predictions {
        state.suggestionBar.currentSuggestions = predictions
      }
      return
    }
    guard word.count >= 2 else {
      if !state.suggestionBar.currentSuggestions.isEmpty { state.suggestionBar.currentSuggestions = [] }
      return
    }
    var items = Array(state.suggestionEngine.suggestions(for: word).prefix(3))
    // When the word is unknown and the bar is offering to change it, his own
    // word sits in the bar too: tapping it keeps the word and teaches it.
    if !items.isEmpty, !state.suggestionEngine.isKnown(word), !items.contains(word) {
      if items.count >= 3 { items.removeLast() }
      items.insert(word, at: min(1, items.count))
    }
    if state.suggestionBar.currentSuggestions != items { state.suggestionBar.currentSuggestions = items }
  }

  /// Arm one-shot shift at an English sentence start (1.28.0). Only
  /// from off, so caps lock and a manual un-shift are never fought;
  /// Arabic has no case and is never touched.
  private func updateAutoCapitalization() {
    let state = self.keyboardState
    guard self.language == .english, state.shiftState == .off else { return }
    if ShiftLogic.shouldAutoShift(
      contextBefore: self.proxy.textBeforeInput(),
      mode: self.proxy.capitalizationMode(),
      enabled: state.autoCapitalizationEnabled,
    ) {
      state.shiftState = .oneShot
    }
  }

  /// A word just ended (space, sentence punctuation, return). This is the one
  /// moment autocorrect may act: replace the word with the single clear
  /// correction, if there is one — and remember the swap so an immediate
  /// backspace puts his own word back. Otherwise an unknown word is counted
  /// toward his personal dictionary.
  ///
  /// 1.28.0: before autocorrect, a snippet trigger or an iOS text
  /// replacement shortcut expands instead (he typed it on purpose —
  /// autocorrect must never get there first), and the word pair is
  /// recorded for next-word prediction.
  private func commitCurrentWord(separator: String) {
    let state = self.keyboardState
    let context = self.proxy.textBeforeInput()
    let word = SuggestionEngine.currentWord(in: context)
    guard word.count >= 2 else { return }
    let previous = SuggestionEngine.previousWord(in: context)
    var finalWord = word
    if !self.proxy.autocorrectSuppressed(), let expansion = self.expansion(for: word) {
      self.proxy.replaceTextBeforeInput(word.count, expansion)
      state.pendingAutocorrect = (
        original: word, replacement: expansion, separator: separator, teachOnUndo: false,
      )
      finalWord = expansion
    } else if
      state.autocorrectEnabled,
      !self.proxy.autocorrectSuppressed(),
      let correction = state.suggestionEngine.autocorrect(for: word)
    {
      self.proxy.replaceTextBeforeInput(word.count, correction)
      state.pendingAutocorrect = (
        original: word, replacement: correction, separator: separator, teachOnUndo: true,
      )
      finalWord = correction
    } else if !state.suggestionEngine.isKnown(word) {
      state.suggestionEngine.learned.recordUse(of: word)
    }
    if !previous.isEmpty {
      state.suggestionEngine.bigrams.record(previous: previous, next: finalWord)
    }
  }

  /// What a finished word expands to, if anything: his snippet
  /// triggers first (with {date}/{time} variables), then his iOS
  /// text-replacement shortcuts from the supplementary lexicon.
  private func expansion(for word: String) -> String? {
    if let snippet = self.keyboardState.snippets.first(where: {
      $0.trigger.lowercased() == word.lowercased()
    }) {
      return SnippetVariables.expand(snippet.replacement)
    }
    return self.keyboardState.suggestionEngine.supplementary.expansion(forShortcut: word)
  }

  private func tapSuggestion(_ item: String) {
    self.noteTextChange()
    let state = self.keyboardState
    let word = state.suggestionBar.currentWord
    if word.isEmpty {
      // A next-word prediction (1.28.0): insert it whole, with its
      // space, and record the pair he just confirmed.
      let previous = SuggestionEngine.previousWord(in: self.proxy.textBeforeInput())
      self.proxy.insertText(item)
      self.proxy.insertSpace()
      if !previous.isEmpty {
        state.suggestionEngine.bigrams.record(previous: previous, next: item)
      }
      state.pendingAutocorrect = nil
      self.refreshSuggestions()
      return
    }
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
      if pending.teachOnUndo {
        state.suggestionEngine.learned.learnImmediately(pending.original)
      }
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
      Spacer(minLength: 0)
      self.micKey
      DeleteKeyButton(
        fixedWidth: 46.kbScaled,
        fillColor: self.functionFill,
        pressedFillColor: self.keyPressedFill,
        keyHeight: Self.toolbarHeight,
        onDeleteCharacter: { self.noteTextChange(); self.handleDeleteCharacter() },
        onDeleteWord: { self.noteTextChange(); self.proxy.deletePreviousWord() },
        onPressEnded: { self.refreshSuggestions() },
      )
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
    self.closeAllPanels()
    switch panel {
    case .emoji: self.keyboardState.showEmojiPanel = true
    case .snippets: self.keyboardState.showSnippetPanel = true
    case .clipboard:
      // His explicit action: capture now (the iOS paste prompt, if it
      // appears, is in context — he asked for the clipboard).
      KeyboardClipboard.refresh(
        into: self.keyboardState,
        capturePasteboard: ClipboardCapturePolicy.shouldCapture(
          autoCaptureEnabled: self.keyboardState.clipboardAutoCaptureEnabled,
          explicitAction: true,
        ),
      )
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
        CharacterKeyButton(
          symbol: key,
          fontSize: 19.kbScaled,
          fixedWidth: keyW,
          fillColor: self.keyFill,
          pressedFillColor: self.keyPressedFill,
          keyHeight: Self.numberRowHeight,
          coordinator: self.keyboardState.keyPressCoordinator,
          onInsert: {
            self.proxy.insertText(key)
            self.refreshSuggestions()
          },
          // No long-press variant on digits (1.29.0): Bola does not
          // want Arabic-Indic digits on the number row.
          onLongPressVariant: nil,
        )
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
              onDeleteCharacter: { self.noteTextChange(); self.handleDeleteCharacter() },
              onDeleteWord: { self.noteTextChange(); self.proxy.deletePreviousWord() },
              onPressEnded: { self.refreshSuggestions() },
            )
          }
        }
      }
    }
  }

  private var shiftIcon: String {
    switch self.keyboardState.shiftState {
    case .off: "shift"
    case .oneShot: "shift.fill"
    case .capsLock: "capslock.fill"
    }
  }

  /// Shift (1.28.0): tap arms one capital, quick double-tap locks
  /// caps, tap again releases. The icon says which state he is in.
  private var shiftKey: some View {
    KeyButton(
      content: .systemImage(self.shiftIcon),
      fixedWidth: 44.kbScaled,
      fillOnPress: true,
      firesHaptic: false,
      fillColor: self.functionFill,
      pressedFillColor: self.keyPressedFill,
      keyHeight: Self.rowHeight,
    ) {
      let now = Date().timeIntervalSinceReferenceDate
      self.keyboardState.shiftState = ShiftLogic.tapped(
        state: self.keyboardState.shiftState,
        now: now,
        lastTapAt: self.keyboardState.lastShiftTapAt,
      )
      self.keyboardState.lastShiftTapAt = now
    }
  }

  // MARK: - Panels

  private var emojiPanel: some View {
    ScrollView {
      LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Self.keyGap), count: 8), spacing: Self.keyGap) {
        ForEach(KeyboardLayouts.emoji, id: \.self) { emoji in
          Button {
            self.noteTextChange()
            self.keyboardState.recordEmojiUse(emoji)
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
                self.noteTextChange()
                self.keyboardState.showSnippetPanel = false
                self.proxy.insertText(SnippetVariables.expand(snippet.replacement))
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

  /// His saved clipboard: everything captured when he opens this panel (or on
  /// keyboard appearance, only with auto-capture on — 1.27.0), newest first.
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
          Text("Nothing saved yet. Copy any text or screenshot, then open this panel and it will be kept here.")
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
            if let image = ClipboardThumbnail.image(for: item) {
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
        KeyboardClipboard.refresh(into: self.keyboardState, capturePasteboard: false)
      } label: {
        Image(systemName: item.isPinned ? "pin.fill" : "pin")
          .font(.system(size: 15.kbScaled))
          .foregroundStyle(item.isPinned ? Color.accentColor : .secondary)
          .frame(width: 30.kbScaled, height: 30.kbScaled)
      }
      .buttonStyle(.plain)

      Button {
        ClipboardHistory.delete(id: item.id)
        KeyboardClipboard.refresh(into: self.keyboardState, capturePasteboard: false)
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
      self.noteTextChange()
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
        onSpace: {
          self.noteTextChange()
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
          // Shift is an English-only idea; switching away clears it,
          // switching back re-arms auto-capitalization if due.
          self.keyboardState.shiftState = .off
          self.refreshSuggestions()
        },
        fillColor: self.keyFill,
        pressedFillColor: self.keyPressedFill,
        barHeight: Self.bottomRowHeight,
      )

      CharacterKeyButton(
        symbol: ".",
        fontSize: 20.kbScaled,
        fixedWidth: 42.kbScaled,
        fillColor: self.functionFill,
        pressedFillColor: self.keyPressedFill,
        keyHeight: Self.bottomRowHeight,
        coordinator: self.keyboardState.keyPressCoordinator,
        onInsert: {
          self.commitCurrentWord(separator: ".")
          self.proxy.insertText(".")
          self.refreshSuggestions()
        },
      )

      self.returnKey
    }
  }

  /// The big blue circular return key from the reference screenshot.
  private var returnKey: some View {
    Button {
      self.noteTextChange()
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

/// The contextual strip above the toolbar, isolated as its own view in
/// 1.26.0: it is the ONLY part of the typing keyboard that observes
/// SuggestionBarState, so a keystroke re-renders this strip alone instead
/// of every key. While he is mid-word it carries the suggestion bar; the
/// rest of the time it is the frequent-emoji strip. Same height either
/// way, so the keyboard never jumps.
private struct SuggestionStripView: View {

  let proxy: KeyboardProxy
  @ObservedObject var keyboardState: KeyboardState
  @ObservedObject var suggestionBar: SuggestionBarState
  let onTapSuggestion: (String) -> Void
  let onEmojiInserted: () -> Void

  init(
    proxy: KeyboardProxy,
    keyboardState: KeyboardState,
    onTapSuggestion: @escaping (String) -> Void,
    onEmojiInserted: @escaping () -> Void,
  ) {
    self.proxy = proxy
    self.keyboardState = keyboardState
    self.suggestionBar = keyboardState.suggestionBar
    self.onTapSuggestion = onTapSuggestion
    self.onEmojiInserted = onEmojiInserted
  }

  private static var height: CGFloat { 32.kbScaled }

  var body: some View {
    if self.shouldShowSuggestions {
      self.suggestionBarView
    } else {
      self.emojiStrip
    }
  }

  private var shouldShowSuggestions: Bool {
    self.keyboardState.suggestionBarEnabled
      && !self.suggestionBar.currentSuggestions.isEmpty
      && !self.keyboardState.showToolsPanel
      && !self.keyboardState.showEmojiPanel
      && !self.keyboardState.showSnippetPanel
      && !self.keyboardState.showClipboardHistory
  }

  private var suggestionBarView: some View {
    HStack(spacing: 0) {
      ForEach(Array(self.suggestionBar.currentSuggestions.enumerated()), id: \.offset) { index, item in
        if index > 0 {
          Divider()
            .frame(height: 18.kbScaled)
        }
        Button {
          self.onTapSuggestion(item)
        } label: {
          Text(verbatim: item)
            .font(.system(
              size: 16.kbScaled,
              weight: item == self.suggestionBar.currentWord ? .regular : .semibold,
            ))
            .foregroundStyle(item == self.suggestionBar.currentWord ? .secondary : .primary)
            .lineLimit(1)
            .frame(maxWidth: .infinity)
            .frame(height: Self.height)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
      }
    }
    .frame(height: Self.height)
  }

  // MARK: - Emoji strip

  /// The emojis he reaches for, one tap away above the toolbar, as in
  /// the reference screenshot. 1.28.0: his own recent emojis lead,
  /// the built-in favourites fill the rest.
  private var emojiStrip: some View {
    ScrollView(.horizontal, showsIndicators: false) {
      HStack(spacing: 2.kbScaled) {
        ForEach(
          RecentEmoji.stripOrder(
            recents: self.suggestionBar.recentEmoji,
            defaults: KeyboardLayouts.frequentEmoji,
          ),
          id: \.self,
        ) { emoji in
          Button {
            self.keyboardState.keyPressCoordinator.nextGeneration()
            self.keyboardState.recordEmojiUse(emoji)
            self.proxy.insertText(emoji)
            self.onEmojiInserted()
          } label: {
            Text(verbatim: emoji)
              .font(.system(size: 22.kbScaled))
              .frame(width: 38.kbScaled, height: Self.height)
          }
          .buttonStyle(.plain)
        }
      }
    }
    .frame(height: Self.height)
  }
}
