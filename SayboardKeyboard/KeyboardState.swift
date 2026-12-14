import Foundation

import QuartzCore
import SwiftUI

/// The suggestion strip's state, isolated from KeyboardState (1.26.0) so a
/// keystroke re-renders only the strip, never the keys. Written only from
/// key handlers, never during a render, and only when values actually
/// change.
@MainActor
final class SuggestionBarState: ObservableObject {
  @Published var currentWord = ""
  @Published var currentSuggestions: [String] = []
  /// Emojis he tapped, most recent first (1.28.0) — strip state, so
  /// recording one re-renders the strip alone, never the keys.
  @Published var recentEmoji: [String] = []
}

@MainActor
final class KeyboardState: ObservableObject {

  @Published var isRecording = false
  @Published var isProcessing = false
  /// An in-keyboard dictation session owns the recording UI (1.29.0,
  /// B2): refresh() must not mirror the app session's shared flags
  /// over it, and level polling stays off — the session drives
  /// audioLevel directly. Set/cleared by the view controller with
  /// session ownership.
  var dictationOwnedLocally = false
  @Published var isSessionActive = false
  @Published var isModelLoading = false
  @Published var hasPreparedModelOnce = false
  /// Whether the App Group container — the shared channel between the app and this
  /// keyboard — resolved at all. A sideload install whose signer did not entitle the
  /// group leaves this false, and the keyboard must say so honestly instead of
  /// blaming the microphone (whose flag it can no longer even read).
  @Published var hasSharedChannel = AppGroup.containerURL != nil
  /// The shared-channel notice is showing in place of the keyboard (1.25.2). It
  /// appears only when he taps the mic while the channel is missing — the
  /// missing channel gates dictation, never typing — and Got It returns him to
  /// the typing keyboard.
  @Published var showSharedChannelNotice = false
  @Published var isMicrophoneAuthorized = false
  @Published var hasFullAccess = false
  @Published var useCustomSpaceBar = false
  @Published var isTranslationMode = false
  @Published var selectedVariantSupportsTranslation = false
  @Published var selectedVariantSpecializesForNeuralEngine = false
  @Published var audioLevel: Float = 0
  @Published var isLowDiskSpace = false
  @Published var hasUsableLLMModel = false
  @Published var isLLMProcessing = false
  @Published var llmEnabled = false
  @Published var llmCustomPrompts = [LLMCustomPrompt]()
  @Published var defaultLLMActionSelection = LLMActionSelection.none
  @Published var longPressLLMAction = LLMActionSelection.none
  @Published var disabledLLMActions = Set<LLMAction>()
  @Published var llmTextHistory = [String]()
  @Published var llmHistoryIndex = -1
  var llmHistorySuffix = ""
  @Published var showLLMActions = false
  @Published var showClipboardHistory = false
  @Published var clipboardItems = [String]()
  @Published var clipboardEntries = [ClipboardItem]()
  @Published var llmError: LLMError?
  @Published var dictationOutcome: DictationOutcome?
  @Published var needsInputModeSwitchKey = false
  @Published var showGlobeKey = true
  @Published var keyboardHapticsEnabled = true
  @Published var keyboardKind = KeyboardKind.standard
  @Published var typingLanguage = TypingLanguage.arabic
  /// English shift (1.28.0): one-shot, caps lock on double-tap, and
  /// auto-armed at sentence starts. See ShiftLogic.
  @Published var shiftState = ShiftState.off
  var isShifted: Bool { self.shiftState.isShifted }
  /// When shift was last tapped, for the caps-lock double-tap window.
  var lastShiftTapAt: TimeInterval?
  @Published var typingPunctuation = false
  @Published var showEmojiPanel = false
  @Published var showSnippetPanel = false
  @Published var showToolsPanel = false
  /// Typing suggestions (1.25.0), split into their own observable object in
  /// 1.26.0: the word being typed and the bar's items change on EVERY
  /// keystroke, and while they lived on KeyboardState each change
  /// re-rendered the whole keyboard — every key, the toolbar, the bottom
  /// row. Now only the strip above the toolbar observes them, so a
  /// keystroke re-renders the strip and nothing else.
  let suggestionBar = SuggestionBarState()
  /// The typing suggestion engine: bundled Arabic dictionary + his learned
  /// words + iOS's text checker for English. Typing only — dictation inserts
  /// never pass through it.
  let suggestionEngine = SuggestionEngine(
    arabic: .arabic,
    learned: LearnedWords(),
    // Created lazily on first English word (1.26.0), not at keyboard load.
    englishProviderFactory: { TextCheckerWordProvider() },
  )

  /// Memory-warning response (1.26.0): drop every cache that is a pure
  /// convenience before iOS decides the extension is expendable.
  func shedCaches() {
    self.suggestionEngine.shedCaches()
    ClipboardThumbnail.shedCache()
  }

  /// One emoji use (1.28.0): promote it in the strip and persist the
  /// order. Strip state only — the keys never re-render for this.
  func recordEmojiUse(_ emoji: String) {
    let updated = RecentEmoji.recording(emoji, into: self.suggestionBar.recentEmoji)
    guard updated != self.suggestionBar.recentEmoji else { return }
    self.suggestionBar.recentEmoji = updated
    self.settings.recentEmoji = updated
  }

  /// The app-Settings switches for the typing features, mirrored in refresh().
  var autocorrectEnabled = true
  var suggestionBarEnabled = true
  var autoCapitalizationEnabled = true
  /// Capture the clipboard on keyboard appearance (1.27.0): off unless he
  /// enabled «حفظ الحافظة تلقائيًا» in the app's Settings. Off means the
  /// pasteboard is read only when he opens the clipboard panel, so iOS
  /// stops showing the "Allow Paste" prompt on every keyboard open.
  var clipboardAutoCaptureEnabled = false
  /// Generations for type-on-press character keys (1.27.0): every
  /// text-changing press takes a new generation so a held key's
  /// long-press variant can tell whether anything else was typed since
  /// it went down (see CharacterKeyPress). Not @Published — it must
  /// never trigger a render.
  let keyPressCoordinator = KeyPressCoordinator()
  /// The last automatic replacement applied (autocorrection, snippet
  /// trigger or lexicon shortcut expansion — 1.28.0), for
  /// backspace-to-undo: verified against the document context before
  /// it is honoured, so a stale record is harmless. Undoing an
  /// autocorrection teaches the original word; undoing an expansion
  /// must not (the trigger was never a word he meant literally).
  var pendingAutocorrect: (
    original: String, replacement: String, separator: String, teachOnUndo: Bool
  )?
  /// The current keyboard size choice, mirrored from the App Group setting so the
  /// in-keyboard size control can show it — and so changing it re-renders the
  /// layout at the new scale.
  @Published var keyboardSizeScale: Double = 1.0
  /// Snippets are loaded once per appearance (in refresh()), not re-read from
  /// UserDefaults on every render the way the layout used to do.
  @Published var snippets = [Snippet]()
  @Published var showsMicHint = false

  /// Last pasteboard changeCount the clipboard capture processed (see
  /// KeyboardClipboard.refresh) — deliberately not @Published: it must never
  /// trigger a render by itself.
  var lastClipboardChangeCount: Int?

  var onStaleLevelDetected: (() -> Void)?

  var openURLAction: ((URL) -> Void)?

  var appearedAt: CFAbsoluteTime = 0

  var canUndoLLM: Bool {
    self.llmHistoryIndex > 0
  }

  var canRedoLLM: Bool {
    self.llmHistoryIndex >= 0 && self.llmHistoryIndex < self.llmTextHistory.count - 1
  }

  var hasLLMHistory: Bool {
    self.llmTextHistory.count > 1
  }

  func clearLLMHistory() {
    self.llmTextHistory = []
    self.llmHistoryIndex = -1
    self.llmHistorySuffix = ""
  }

  func bootstrapLayoutSettings() {
    // No synchronize() before reading (1.26.0): the shared defaults are
    // served current by cfprefsd, and the legacy flush could stall the
    // main thread inside the keyboard's opening animation. Write-side
    // synchronize() calls in the dictation handshake are untouched.
    self.publish(\.keyboardKind, self.settings.typingModeEnabled ? .typing : self.settings.keyboardKind)
    // Arabic first, every time the keyboard opens: he writes Arabic, English is the exception.
    // A language he saved by swiping in an earlier session must not greet him on the next one;
    // the spacebar swipe still switches for the rest of the current session (and refresh()
    // below keeps that in-session choice, because the swipe writes the same setting).
    self.typingLanguage = .arabic
    self.settings.typingLanguage = .arabic
    self.publish(\.keyboardHapticsEnabled, self.settings.keyboardHapticsEnabled)
  }

  /// Assign a published mirror only when it actually changed (1.26.0):
  /// @Published fires on every assignment, changed or not, and refresh()
  /// mirrors ~25 values on every appearance — that was ~25 whole-keyboard
  /// re-renders before the first key could be tapped.
  private func publish<Value: Equatable>(
    _ keyPath: ReferenceWritableKeyPath<KeyboardState, Value>,
    _ value: Value,
  ) {
    if self[keyPath: keyPath] != value {
      self[keyPath: keyPath] = value
    }
  }

  func refresh() {
    // Read-side synchronize() removed (1.26.0) — see bootstrapLayoutSettings.
    if self.dictationOwnedLocally {
      // B2: an in-keyboard session owns isRecording/isProcessing/
      // audioLevel locally; the shared flags belong to the app
      // session and must not overwrite the panel mid-dictation.
      // Opening-state reset is likewise skipped — the recording
      // panel is the state.
    } else {
      var recording = self.settings.isRecording
      let sessionActive = self.settings.isSessionActive
      if recording, !sessionActive {
        recording = false
        self.settings.isRecording = false
      }
      self.publish(\.isRecording, recording)
      self.publish(\.isSessionActive, sessionActive)
      self.publish(\.isProcessing, false)
      self.publish(\.isModelLoading, self.settings.isModelLoading)
    }
    self.publish(\.hasPreparedModelOnce, self.settings.hasPreparedModelOnce)
    self.publish(\.hasSharedChannel, AppGroup.containerURL != nil)
    if self.hasSharedChannel {
      // The channel is back (e.g. he reinstalled through a signer that entitles
      // the group): the notice has nothing left to warn about.
      self.publish(\.showSharedChannelNotice, false)
    }
    self.publish(\.isMicrophoneAuthorized, self.settings.isMicrophoneAuthorized)
    self.publish(\.useCustomSpaceBar, self.settings.useCustomSpaceBar)
    self.publish(\.keyboardKind, self.settings.typingModeEnabled ? .typing : self.settings.keyboardKind)
    if !self.dictationOwnedLocally {
      self.resetForOpening()
    }
    let selectedVariant = self.settings.selectedVariant
    self.publish(\.selectedVariantSupportsTranslation, selectedVariant.supportsTranslation)
    self.publish(
      \.selectedVariantSpecializesForNeuralEngine,
      selectedVariant.specializesForNeuralEngine(),
    )
    if !selectedVariant.supportsTranslation {
      self.publish(\.isTranslationMode, false)
      self.settings.isTranslationMode = false
    }
    self.publish(\.hasUsableLLMModel, self.settings.hasUsableLLMModel)
    self.publish(\.isLLMProcessing, self.settings.isLLMProcessing)
    self.publish(\.llmEnabled, self.settings.llmEnabled)
    self.publish(\.llmCustomPrompts, self.settings.llmCustomPrompts)
    self.publish(\.defaultLLMActionSelection, self.settings.defaultLLMActionSelection)
    self.publish(\.longPressLLMAction, self.settings.longPressLLMAction)
    self.publish(\.disabledLLMActions, self.settings.disabledLLMActions)
    self.publish(\.showGlobeKey, self.settings.showGlobeKey)
    self.publish(\.needsInputModeSwitchKey, self.settings.needsInputModeSwitchKey)
    self.publish(\.keyboardHapticsEnabled, self.settings.keyboardHapticsEnabled)
    self.publish(\.keyboardSizeScale, self.settings.keyboardSizeScale)
    self.autocorrectEnabled = self.settings.autocorrectEnabled
    self.suggestionBarEnabled = self.settings.suggestionBarEnabled
    self.autoCapitalizationEnabled = self.settings.autoCapitalizationEnabled
    self.clipboardAutoCaptureEnabled = self.settings.clipboardAutoCaptureEnabled
    let recents = self.settings.recentEmoji
    if self.suggestionBar.recentEmoji != recents {
      self.suggestionBar.recentEmoji = recents
    }
    self.suggestionEngine.warmUp()
    self.publish(\.snippets, self.settings.snippets.filter(\.isEnabled))
    self.checkDiskSpace()
  }

  /// Every appearance opens on the Arabic letters layout (1.28.0):
  /// no panel — emoji included — is ever restored as the opening
  /// state; panels open only from their buttons. The extension
  /// process survives between appearances, so this reset is the only
  /// thing standing between him and last session's emoji page.
  func resetForOpening() {
    let opening = KeyboardOpeningState.initial
    self.publish(\.typingLanguage, opening.typingLanguage)
    self.settings.typingLanguage = opening.typingLanguage
    self.publish(\.typingPunctuation, opening.typingPunctuation)
    self.publish(\.showEmojiPanel, opening.showEmojiPanel)
    self.publish(\.showClipboardHistory, opening.showClipboardHistory)
    self.publish(\.showSnippetPanel, opening.showSnippetPanel)
    self.publish(\.showToolsPanel, opening.showToolsPanel)
    self.publish(\.shiftState, opening.shiftState)
  }

  func syncModelLoading() {
    self.settings.synchronize()
    self.isModelLoading = self.settings.isModelLoading
    self.hasPreparedModelOnce = self.settings.hasPreparedModelOnce
  }

  func syncOnboardingPractice(hostProcessID: Int?) {
    self.showsMicHint = self.settings.showsMicHint(hostProcessID: hostProcessID)
    if self.settings.isOnboardingPracticeHost(hostProcessID) {
      TranscriptionBridge.postDarwinNotification(DarwinNotificationName.keyboardShownInPractice)
    }
  }

  func dismissMicHint() {
    guard self.showsMicHint else { return }
    withAnimation(.easeOut(duration: 0.2)) {
      self.showsMicHint = false
    }
    self.settings.isMicHintDismissed = true
  }

  func toggleTranslationMode() {
    self.isTranslationMode.toggle()
    self.settings.isTranslationMode = self.isTranslationMode
  }

  func startLevelPolling() {
    guard self.displayLink == nil else { return }
    self.lastPolledLevel = 0
    self.lastLevelChangeTime = CACurrentMediaTime()
    self.staleLevelDetected = false
    let target = DisplayLinkTarget { [weak self] in
      guard let self else { return false }
      self.pollAudioLevel()
      return true
    }
    let link = CADisplayLink(target: target, selector: #selector(DisplayLinkTarget.tick))
    link.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 20, preferred: 20)
    link.add(to: .main, forMode: .common)
    target.link = link
    self.displayLinkTarget = target
    self.displayLink = link
  }

  func stopLevelPolling() {
    self.displayLink?.invalidate()
    self.displayLink = nil
    self.displayLinkTarget = nil
    self.audioLevel = 0
  }

  private static let staleLevelThreshold: TimeInterval = 2

  private let settings = SharedSettings()
  private let levelBridge = AudioLevelBridge(mode: .reader)
  private var displayLink: CADisplayLink?
  private var displayLinkTarget: DisplayLinkTarget?
  private var lastLevelChangeTime: CFTimeInterval = 0
  private var lastPolledLevel: Float = 0
  private var pollCount = 0
  private var staleLevelDetected = false

  private func checkDiskSpace() {
    self.publish(\.isLowDiskSpace, DiskSpace.isLow())
  }

  private func pollAudioLevel() {
    let newLevel = self.levelBridge.readLevel()
    let now = CACurrentMediaTime()

    if newLevel != self.lastPolledLevel {
      self.lastPolledLevel = newLevel
      self.lastLevelChangeTime = now
    }

    if newLevel != self.audioLevel {
      withAnimation(.interpolatingSpring(duration: 0.08, bounce: 0)) {
        self.audioLevel = newLevel
      }
    }

    self.pollCount += 1
    if self.pollCount % 20 == 0 { }

    if
      !self.staleLevelDetected,
      self.isRecording,
      self.lastLevelChangeTime > 0,
      now - self.lastLevelChangeTime >= Self.staleLevelThreshold
    {
      self.staleLevelDetected = true
      self.stopLevelPolling()
      self.onStaleLevelDetected?()
    }
  }
}

private final class DisplayLinkTarget: NSObject {

  init(callback: @escaping () -> Bool) {
    self.callback = callback
  }

  weak var link: CADisplayLink?

  @objc
  func tick() {
    if !self.callback() {
      self.link?.invalidate()
    }
  }

  private let callback: () -> Bool
}
