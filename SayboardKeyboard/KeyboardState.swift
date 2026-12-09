import Foundation

import QuartzCore
import SwiftUI

@MainActor
final class KeyboardState: ObservableObject {

  @Published var isRecording = false
  @Published var isProcessing = false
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
  @Published var isShifted = false
  @Published var typingPunctuation = false
  @Published var showEmojiPanel = false
  @Published var showSnippetPanel = false
  @Published var showToolsPanel = false
  /// Typing suggestions (1.25.0): the word currently being typed and the bar's
  /// items for it (up to three, possibly including the word itself as the
  /// "keep my word" entry). Written only from key handlers, never during a
  /// render, and only when they actually change.
  @Published var currentWord = ""
  @Published var currentSuggestions: [String] = []
  /// The typing suggestion engine: bundled Arabic dictionary + his learned
  /// words + iOS's text checker for English. Typing only — dictation inserts
  /// never pass through it.
  let suggestionEngine = SuggestionEngine(
    arabic: .arabic,
    learned: LearnedWords(),
    englishProvider: TextCheckerWordProvider(),
  )
  /// The app-Settings switches for the typing features, mirrored in refresh().
  var autocorrectEnabled = true
  var suggestionBarEnabled = true
  /// The last autocorrection applied, for backspace-to-undo: verified against
  /// the document context before it is honoured, so a stale record is harmless.
  var pendingAutocorrect: (original: String, replacement: String, separator: String)?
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
    self.settings.synchronize()
    self.keyboardKind = self.settings.typingModeEnabled ? .typing : self.settings.keyboardKind
    // Arabic first, every time the keyboard opens: he writes Arabic, English is the exception.
    // A language he saved by swiping in an earlier session must not greet him on the next one;
    // the spacebar swipe still switches for the rest of the current session (and refresh()
    // below keeps that in-session choice, because the swipe writes the same setting).
    self.typingLanguage = .arabic
    self.settings.typingLanguage = .arabic
    self.keyboardHapticsEnabled = self.settings.keyboardHapticsEnabled
  }

  func refresh() {
    self.settings.synchronize()
    let prevRec = self.isRecording
    let prevSession = self.isSessionActive
    self.isRecording = self.settings.isRecording
    self.isSessionActive = self.settings.isSessionActive
    if self.isRecording, !self.isSessionActive {
      self.isRecording = false
      self.settings.isRecording = false
    }
    self.isProcessing = false
    self.isModelLoading = self.settings.isModelLoading
    self.hasPreparedModelOnce = self.settings.hasPreparedModelOnce
    self.hasSharedChannel = AppGroup.containerURL != nil
    if self.hasSharedChannel {
      // The channel is back (e.g. he reinstalled through a signer that entitles
      // the group): the notice has nothing left to warn about.
      self.showSharedChannelNotice = false
    }
    self.isMicrophoneAuthorized = self.settings.isMicrophoneAuthorized
    self.useCustomSpaceBar = self.settings.useCustomSpaceBar
    self.keyboardKind = self.settings.typingModeEnabled ? .typing : self.settings.keyboardKind
    self.typingLanguage = self.settings.typingLanguage
    let selectedVariant = self.settings.selectedVariant
    self.selectedVariantSupportsTranslation = selectedVariant.supportsTranslation
    self.selectedVariantSpecializesForNeuralEngine = selectedVariant.specializesForNeuralEngine()
    if !selectedVariant.supportsTranslation {
      self.isTranslationMode = false
      self.settings.isTranslationMode = false
    }
    if self.isRecording != prevRec || self.isSessionActive != prevSession { }
    self.hasUsableLLMModel = self.settings.hasUsableLLMModel
    self.isLLMProcessing = self.settings.isLLMProcessing
    self.llmEnabled = self.settings.llmEnabled
    self.llmCustomPrompts = self.settings.llmCustomPrompts
    self.defaultLLMActionSelection = self.settings.defaultLLMActionSelection
    self.longPressLLMAction = self.settings.longPressLLMAction
    self.disabledLLMActions = self.settings.disabledLLMActions
    self.showGlobeKey = self.settings.showGlobeKey
    self.needsInputModeSwitchKey = self.settings.needsInputModeSwitchKey
    self.keyboardHapticsEnabled = self.settings.keyboardHapticsEnabled
    self.keyboardSizeScale = self.settings.keyboardSizeScale
    self.autocorrectEnabled = self.settings.autocorrectEnabled
    self.suggestionBarEnabled = self.settings.suggestionBarEnabled
    self.suggestionEngine.warmUp()
    self.snippets = self.settings.snippets.filter(\.isEnabled)
    self.checkDiskSpace()
    let _ = self.displayLink != nil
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
    self.isLowDiskSpace = DiskSpace.isLow()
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
