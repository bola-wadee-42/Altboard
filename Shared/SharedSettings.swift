import Foundation

struct SharedSettings {

  init() {
    self.init(defaults: AppGroup.sharedDefaults ?? .standard)
  }

  init(defaults: UserDefaults) {
    self.defaults = defaults
    _ = Self.registration
  }

  static let keyboardRequestTTL: TimeInterval = 3.0

  let defaults: UserDefaults

  var selectedVariant: ModelVariant {
    get {
      // 1.23.0: Apple Arabic is the only speech model. Any raw value saved by an older
      // build (Whisper, Parakeet, Moonshine) fails to decode or is not offered, and the
      // selection migrates to Apple Arabic instead of breaking dictation.
      guard
        let raw = defaults.string(forKey: SharedKey.selectedVariant),
        let variant = ModelVariant(rawValue: raw),
        ModelVariant.offered.contains(variant)
      else {
        return .appleArabic
      }
      return variant
    }
    nonmutating set { defaults.set(newValue.rawValue, forKey: SharedKey.selectedVariant) }
  }

  /// User-chosen keyboard size: multiplies every keyboard height. 1.0 is the 1.22.0 size.
  var keyboardSizeScale: Double {
    get {
      let stored = defaults.double(forKey: SharedKey.keyboardSizeScale)
      guard stored > 0 else { return 1.0 }
      return min(max(stored, 0.8), 1.4)
    }
    nonmutating set { defaults.set(newValue, forKey: SharedKey.keyboardSizeScale) }
  }

  var isRecording: Bool {
    get { self.defaults.bool(forKey: SharedKey.isRecording) }
    nonmutating set { defaults.set(newValue, forKey: SharedKey.isRecording) }
  }

  var lastDictationOutcome: DictationOutcome? {
    get { self.defaults.string(forKey: SharedKey.lastDictationOutcome).flatMap(DictationOutcome.init(rawValue:)) }
    nonmutating set { defaults.set(newValue?.rawValue, forKey: SharedKey.lastDictationOutcome) }
  }

  var keyboardRequestedDictation: Bool {
    get { self.defaults.bool(forKey: SharedKey.keyboardRequestedDictation) }
    nonmutating set { defaults.set(newValue, forKey: SharedKey.keyboardRequestedDictation) }
  }

  var keyboardRequestedDictationAt: TimeInterval {
    get { self.defaults.double(forKey: SharedKey.keyboardRequestedDictationAt) }
    nonmutating set { defaults.set(newValue, forKey: SharedKey.keyboardRequestedDictationAt) }
  }

  var isSessionActive: Bool {
    get { self.defaults.bool(forKey: SharedKey.isSessionActive) }
    nonmutating set { defaults.set(newValue, forKey: SharedKey.isSessionActive) }
  }

  var mainAppHeartbeat: TimeInterval {
    get { self.defaults.double(forKey: SharedKey.mainAppHeartbeat) }
    nonmutating set { defaults.set(newValue, forKey: SharedKey.mainAppHeartbeat) }
  }

  var sessionAutoStopPolicy: SessionAutoStopPolicy {
    get {
      guard
        let raw = defaults.string(forKey: SharedKey.sessionAutoStopPolicy),
        let policy = SessionAutoStopPolicy(rawValue: raw)
      else {
        return .fifteenMinutes
      }
      return policy
    }
    nonmutating set { defaults.set(newValue.rawValue, forKey: SharedKey.sessionAutoStopPolicy) }
  }

  var keyboardKind: KeyboardKind {
    get {
      guard
        let raw = defaults.string(forKey: SharedKey.keyboardKind),
        let kind = KeyboardKind(rawValue: raw)
      else {
        return .standard
      }
      return kind
    }
    nonmutating set { defaults.set(newValue.rawValue, forKey: SharedKey.keyboardKind) }
  }

  var hostBundleId: String? {
    get { self.defaults.string(forKey: SharedKey.hostBundleId) }
    nonmutating set { defaults.set(newValue, forKey: SharedKey.hostBundleId) }
  }

  var canResolveHostApplication: Bool {
    get {
      guard self.defaults.object(forKey: SharedKey.canResolveHostApplication) != nil else {
        return !OperatingSystem.isHostBundleIdBroken
      }
      return self.defaults.bool(forKey: SharedKey.canResolveHostApplication)
    }
    nonmutating set { defaults.set(newValue, forKey: SharedKey.canResolveHostApplication) }
  }

  var retentionPolicy: HistoryRetentionPolicy {
    get {
      guard
        let raw = defaults.string(forKey: SharedKey.retentionPolicy),
        let policy = HistoryRetentionPolicy(rawValue: raw)
      else {
        return .forever
      }
      return policy
    }
    nonmutating set { defaults.set(newValue.rawValue, forKey: SharedKey.retentionPolicy) }
  }

  var downloadInProgressVariants: Set<ModelVariant> {
    get {
      guard let rawValues = defaults.stringArray(forKey: SharedKey.downloadInProgressVariants) else {
        return []
      }
      return Set(rawValues.compactMap { ModelVariant(rawValue: $0) })
    }
    nonmutating set {
      if newValue.isEmpty {
        defaults.removeObject(forKey: SharedKey.downloadInProgressVariants)
      } else {
        defaults.set(newValue.map(\.rawValue), forKey: SharedKey.downloadInProgressVariants)
      }
    }
  }

  var preferredLanguagesPerVariant: [String: [String]] {
    get {
      guard let data = defaults.data(forKey: SharedKey.preferredLanguagesPerVariant) else {
        return [:]
      }
      return (try? JSONDecoder().decode([String: [String]].self, from: data)) ?? [:]
    }
    nonmutating set {
      if newValue.isEmpty {
        defaults.removeObject(forKey: SharedKey.preferredLanguagesPerVariant)
      } else {
        let data = try? JSONEncoder().encode(newValue)
        defaults.set(data, forKey: SharedKey.preferredLanguagesPerVariant)
      }
    }
  }

  var hasUsableModel: Bool {
    get { self.defaults.bool(forKey: SharedKey.hasUsableModel) }
    nonmutating set { defaults.set(newValue, forKey: SharedKey.hasUsableModel) }
  }


  var audioLevel: Float {
    get { self.defaults.float(forKey: SharedKey.audioLevel) }
    nonmutating set { defaults.set(newValue, forKey: SharedKey.audioLevel) }
  }

  var isMicrophoneAuthorized: Bool {
    get { self.defaults.bool(forKey: SharedKey.isMicrophoneAuthorized) }
    nonmutating set { defaults.set(newValue, forKey: SharedKey.isMicrophoneAuthorized) }
  }

  var hasFullAccess: Bool {
    get { self.defaults.bool(forKey: SharedKey.hasFullAccess) }
    nonmutating set { defaults.set(newValue, forKey: SharedKey.hasFullAccess) }
  }

  var isModelLoading: Bool {
    get { self.defaults.bool(forKey: SharedKey.isModelLoading) }
    nonmutating set { defaults.set(newValue, forKey: SharedKey.isModelLoading) }
  }

  var hasPreparedModelOnce: Bool {
    get { self.defaults.bool(forKey: SharedKey.hasPreparedModelOnce) }
    nonmutating set { defaults.set(newValue, forKey: SharedKey.hasPreparedModelOnce) }
  }

  var useCustomSpaceBar: Bool {
    get { self.defaults.bool(forKey: SharedKey.useCustomSpaceBar) }
    nonmutating set { defaults.set(newValue, forKey: SharedKey.useCustomSpaceBar) }
  }

  var showGlobeKey: Bool {
    get { self.defaults.bool(forKey: SharedKey.showGlobeKey) }
    nonmutating set { defaults.set(newValue, forKey: SharedKey.showGlobeKey) }
  }

  var keyboardHapticsEnabled: Bool {
    get { self.defaults.bool(forKey: SharedKey.keyboardHapticsEnabled) }
    nonmutating set { defaults.set(newValue, forKey: SharedKey.keyboardHapticsEnabled) }
  }

  var periodShortcutEnabled: Bool {
    get { self.defaults.bool(forKey: SharedKey.periodShortcutEnabled) }
    nonmutating set { defaults.set(newValue, forKey: SharedKey.periodShortcutEnabled) }
  }

  /// Typing autocorrect (1.25.0): on unless he turns it off in the app's
  /// Settings → Keyboard. The keyboard reads the same App Group value.
  var autocorrectEnabled: Bool {
    get { self.boolDefaultingTrue(SharedKey.autocorrectEnabled) }
    nonmutating set { defaults.set(newValue, forKey: SharedKey.autocorrectEnabled) }
  }

  /// The typing suggestion bar: on unless he turns it off in the app's Settings.
  var suggestionBarEnabled: Bool {
    get { self.boolDefaultingTrue(SharedKey.suggestionBarEnabled) }
    nonmutating set { defaults.set(newValue, forKey: SharedKey.suggestionBarEnabled) }
  }

  /// Capture the clipboard into history on every keyboard appearance
  /// (1.27.0): OFF unless he turns it on in the app's Settings →
  /// Keyboard («حفظ الحافظة تلقائيًا»). Reading the pasteboard on
  /// appearance is what made iOS show the "Allow Paste" prompt over and
  /// over; with this off, capture happens only when he opens the
  /// clipboard panel himself. See ClipboardCapturePolicy.
  var clipboardAutoCaptureEnabled: Bool {
    get { self.defaults.bool(forKey: SharedKey.clipboardAutoCaptureEnabled) }
    nonmutating set { defaults.set(newValue, forKey: SharedKey.clipboardAutoCaptureEnabled) }
  }

  /// In-keyboard dictation experiment (1.29.0): OFF unless he turns on
  /// «الإملاء من جوه الكيبورد» in the app's Settings → Keyboard. Off
  /// means no web view is ever created in the keyboard and the mic tap
  /// is exactly today's app-switch behaviour. An absent value reads
  /// false, so every existing install starts opted out.
  var inKeyboardDictationEnabled: Bool {
    get { self.defaults.bool(forKey: SharedKey.inKeyboardDictationEnabled) }
    nonmutating set { defaults.set(newValue, forKey: SharedKey.inKeyboardDictationEnabled) }
  }

  /// Persisted latch state for the experiment (B6 crash-loop guard,
  /// M7 capture-failure latch). Written by the keyboard, cleared by
  /// the app when the toggle is cycled.
  var inKeyboardLatchState: InKeyboardLatchState {
    get {
      InKeyboardLatchState(
        attachMarker: self.defaults.bool(forKey: SharedKey.inKeyboardAttachMarker),
        crashLatched: self.defaults.bool(forKey: SharedKey.inKeyboardCrashLatched),
        captureFailedLatched: self.defaults.bool(forKey: SharedKey.inKeyboardCaptureFailedLatched),
      )
    }
    nonmutating set {
      defaults.set(newValue.attachMarker, forKey: SharedKey.inKeyboardAttachMarker)
      defaults.set(newValue.crashLatched, forKey: SharedKey.inKeyboardCrashLatched)
      defaults.set(newValue.captureFailedLatched, forKey: SharedKey.inKeyboardCaptureFailedLatched)
    }
  }

  /// An in-keyboard outcome message waiting for the next keyboard
  /// appearance (B4: the field changed / keyboard was dismissed, so
  /// the message could not show where the dictation happened). Shown
  /// once and cleared on appearance. Deliberately separate from
  /// lastDictationOutcome, which belongs to the app path.
  var inKeyboardPendingOutcome: DictationOutcome? {
    get {
      self.defaults.string(forKey: SharedKey.inKeyboardPendingOutcome)
        .flatMap(DictationOutcome.init(rawValue:))
    }
    nonmutating set { defaults.set(newValue?.rawValue, forKey: SharedKey.inKeyboardPendingOutcome) }
  }

  /// One-line in-keyboard diagnostics (resolved locale, on-device and
  /// availability flags, sample rate, latch state) written by the
  /// keyboard at dictation start/failure for Copy Diagnostics (M1).
  /// Never contains transcript text or audio.
  var inKeyboardDiagnostics: String? {
    get { self.defaults.string(forKey: SharedKey.inKeyboardDiagnostics) }
    nonmutating set { defaults.set(newValue, forKey: SharedKey.inKeyboardDiagnostics) }
  }

  /// His personal dictionary: words he typed that are in no word list, with how
  /// often he used them and the form he typed. See LearnedWords.
  var learnedWordEntries: [String: LearnedWordEntry] {
    get {
      guard let data = defaults.data(forKey: SharedKey.learnedWords) else { return [:] }
      return (try? JSONDecoder().decode([String: LearnedWordEntry].self, from: data)) ?? [:]
    }
    nonmutating set {
      if newValue.isEmpty {
        defaults.removeObject(forKey: SharedKey.learnedWords)
      } else {
        defaults.set(try? JSONEncoder().encode(newValue), forKey: SharedKey.learnedWords)
      }
    }
  }

  /// His learned next-word pairs (1.28.0): previous word (lowercased)
  /// to the words he typed after it, with counts. See LearnedBigrams.
  var learnedBigramEntries: [String: [String: Int]] {
    get {
      guard let data = defaults.data(forKey: SharedKey.learnedBigrams) else { return [:] }
      return (try? JSONDecoder().decode([String: [String: Int]].self, from: data)) ?? [:]
    }
    nonmutating set {
      if newValue.isEmpty {
        defaults.removeObject(forKey: SharedKey.learnedBigrams)
      } else {
        defaults.set(try? JSONEncoder().encode(newValue), forKey: SharedKey.learnedBigrams)
      }
    }
  }

  /// Emojis he tapped, most recent first (1.28.0). See RecentEmoji.
  var recentEmoji: [String] {
    get { defaults.stringArray(forKey: SharedKey.recentEmoji) ?? [] }
    nonmutating set { defaults.set(newValue, forKey: SharedKey.recentEmoji) }
  }

  /// English sentence-start capitalization (1.28.0): on unless he
  /// turns it off in the app's Settings → Keyboard.
  var autoCapitalizationEnabled: Bool {
    get { self.boolDefaultingTrue(SharedKey.autoCapitalizationEnabled) }
    nonmutating set { defaults.set(newValue, forKey: SharedKey.autoCapitalizationEnabled) }
  }

  var alsoCopyToClipboard: Bool {
    get { self.defaults.bool(forKey: SharedKey.alsoCopyToClipboard) }
    nonmutating set { defaults.set(newValue, forKey: SharedKey.alsoCopyToClipboard) }
  }

  var needsInputModeSwitchKey: Bool {
    get { self.defaults.bool(forKey: SharedKey.needsInputModeSwitchKey) }
    nonmutating set { defaults.set(newValue, forKey: SharedKey.needsInputModeSwitchKey) }
  }

  var isTranslationMode: Bool {
    get { self.defaults.bool(forKey: SharedKey.isTranslationMode) }
    nonmutating set { defaults.set(newValue, forKey: SharedKey.isTranslationMode) }
  }

  var defaultWritingStyle: WritingStyle {
    get {
      guard
        let raw = defaults.string(forKey: SharedKey.defaultWritingStyle),
        let style = WritingStyle(stored: raw)
      else {
        return .formal
      }
      return style
    }
    nonmutating set { defaults.set(newValue.rawValue, forKey: SharedKey.defaultWritingStyle) }
  }

  var downloadStartedAt: Date? {
    get {
      let interval = self.defaults.double(forKey: SharedKey.downloadStartedAt)
      return interval > 0 ? Date(timeIntervalSince1970: interval) : nil
    }
    nonmutating set {
      if let newValue {
        defaults.set(newValue.timeIntervalSince1970, forKey: SharedKey.downloadStartedAt)
      } else {
        defaults.removeObject(forKey: SharedKey.downloadStartedAt)
      }
    }
  }

  var selectedLLMVariant: LLMModelVariant {
    get {
      guard
        let raw = defaults.string(forKey: SharedKey.selectedLLMVariant),
        let variant = LLMModelVariant(rawValue: raw),
        LLMModelVariant.offered.contains(variant)
      else {
        return .qwen3Small
      }
      return variant
    }
    nonmutating set { defaults.set(newValue.rawValue, forKey: SharedKey.selectedLLMVariant) }
  }

  var completedLLMUpgradeFrom: LLMModelVariant? {
    get {
      guard let raw = defaults.string(forKey: SharedKey.completedLLMUpgradeFrom) else { return nil }
      return LLMModelVariant(rawValue: raw)
    }
    nonmutating set {
      if let newValue {
        defaults.set(newValue.rawValue, forKey: SharedKey.completedLLMUpgradeFrom)
      } else {
        defaults.removeObject(forKey: SharedKey.completedLLMUpgradeFrom)
      }
    }
  }

  var llmDownloadInProgressVariants: Set<LLMModelVariant> {
    get {
      guard let rawValues = defaults.stringArray(forKey: SharedKey.llmDownloadInProgressVariants) else {
        return []
      }
      return Set(rawValues.compactMap { LLMModelVariant(rawValue: $0) })
    }
    nonmutating set {
      if newValue.isEmpty {
        defaults.removeObject(forKey: SharedKey.llmDownloadInProgressVariants)
      } else {
        defaults.set(newValue.map(\.rawValue), forKey: SharedKey.llmDownloadInProgressVariants)
      }
    }
  }

  var declinedLLMUpgrades: Set<LLMModelVariant> {
    get {
      guard let rawValues = defaults.stringArray(forKey: SharedKey.declinedLLMUpgrades) else {
        return []
      }
      return Set(rawValues.compactMap { LLMModelVariant(rawValue: $0) })
    }
    nonmutating set {
      if newValue.isEmpty {
        defaults.removeObject(forKey: SharedKey.declinedLLMUpgrades)
      } else {
        defaults.set(newValue.map(\.rawValue), forKey: SharedKey.declinedLLMUpgrades)
      }
    }
  }

  var hasUsableLLMModel: Bool {
    get { self.defaults.bool(forKey: SharedKey.hasUsableLLMModel) }
    nonmutating set { defaults.set(newValue, forKey: SharedKey.hasUsableLLMModel) }
  }

  var isLLMProcessing: Bool {
    get { self.defaults.bool(forKey: SharedKey.isLLMProcessing) }
    nonmutating set { defaults.set(newValue, forKey: SharedKey.isLLMProcessing) }
  }

  var llmEnabled: Bool {
    get { self.defaults.bool(forKey: SharedKey.llmEnabled) }
    nonmutating set { defaults.set(newValue, forKey: SharedKey.llmEnabled) }
  }

  var defaultLLMActionSelection: LLMActionSelection {
    get {
      if let data = defaults.data(forKey: SharedKey.defaultLLMActionSelection) {
        if let selection = try? JSONDecoder().decode(LLMActionSelection.self, from: data) {
          return selection
        }
      }
      if
        let raw = defaults.string(forKey: SharedKey.defaultLLMAction),
        let action = LLMAction(rawValue: raw)
      {
        let migrated = LLMActionSelection.preset(action)
        let data = try? JSONEncoder().encode(migrated)
        self.defaults.set(data, forKey: SharedKey.defaultLLMActionSelection)
        self.defaults.removeObject(forKey: SharedKey.defaultLLMAction)
        return migrated
      }
      return .none
    }
    nonmutating set {
      let data = try? JSONEncoder().encode(newValue)
      defaults.set(data, forKey: SharedKey.defaultLLMActionSelection)
      defaults.removeObject(forKey: SharedKey.defaultLLMAction)
    }
  }

  var llmCustomPrompts: [LLMCustomPrompt] {
    get {
      guard let data = defaults.data(forKey: SharedKey.llmCustomPrompts) else { return [] }
      return (try? JSONDecoder().decode([LLMCustomPrompt].self, from: data)) ?? []
    }
    nonmutating set {
      let data = try? JSONEncoder().encode(newValue)
      defaults.set(data, forKey: SharedKey.llmCustomPrompts)
    }
  }

  var longPressLLMAction: LLMActionSelection {
    get {
      guard let data = defaults.data(forKey: SharedKey.longPressLLMAction) else { return .none }
      return (try? JSONDecoder().decode(LLMActionSelection.self, from: data)) ?? .none
    }
    nonmutating set {
      let data = try? JSONEncoder().encode(newValue)
      defaults.set(data, forKey: SharedKey.longPressLLMAction)
    }
  }

  var disabledLLMActions: Set<LLMAction> {
    get {
      guard let rawValues = defaults.stringArray(forKey: SharedKey.disabledLLMActions) else {
        return []
      }
      return Set(rawValues.compactMap { LLMAction(rawValue: $0) })
    }
    nonmutating set {
      if newValue.isEmpty {
        defaults.removeObject(forKey: SharedKey.disabledLLMActions)
      } else {
        defaults.set(newValue.map(\.rawValue), forKey: SharedKey.disabledLLMActions)
      }
    }
  }

  var dictationSessionToken: String? {
    get { self.defaults.string(forKey: SharedKey.dictationSessionToken) }
    nonmutating set { defaults.set(newValue, forKey: SharedKey.dictationSessionToken) }
  }

  /// Set by the keyboard's Cancel button during a dictation: the next stop drops the recording
  /// untranscribed instead of inserting its text. Consumed (cleared) by the app's stop path.
  var dictationDiscardRequested: Bool {
    get { self.defaults.bool(forKey: SharedKey.dictationDiscardRequested) }
    nonmutating set { defaults.set(newValue, forKey: SharedKey.dictationDiscardRequested) }
  }

  var snippets: [Snippet] {
    get {
      guard let data = defaults.data(forKey: SharedKey.snippets) else {
        return []
      }
      return (try? JSONDecoder().decode([Snippet].self, from: data)) ?? []
    }
    nonmutating set {
      let data = try? JSONEncoder().encode(newValue)
      defaults.set(data, forKey: SharedKey.snippets)
    }
  }

  var lastDictationError: String? {
    get { self.defaults.string(forKey: SharedKey.lastDictationError) }
    nonmutating set { self.defaults.set(newValue, forKey: SharedKey.lastDictationError) }
  }

  var modelLoaded: Bool {
    get { self.defaults.bool(forKey: SharedKey.modelLoaded) }
    nonmutating set { self.defaults.set(newValue, forKey: SharedKey.modelLoaded) }
  }

  /// On by default: the typing keyboard is the keyboard. Only an explicit opt-out turns it off.
  var typingModeEnabled: Bool {
    get {
      guard let value = self.defaults.object(forKey: SharedKey.typingModeEnabled) as? Bool else { return true }
      return value
    }
    nonmutating set { self.defaults.set(newValue, forKey: SharedKey.typingModeEnabled) }
  }

  var typingLanguage: TypingLanguage {
    get {
      guard
        let raw = defaults.string(forKey: SharedKey.typingLanguage),
        let language = TypingLanguage(rawValue: raw)
      else {
        return .arabic
      }
      return language
    }
    nonmutating set { defaults.set(newValue.rawValue, forKey: SharedKey.typingLanguage) }
  }

  var dictationTrace: [String] {
    get { self.defaults.stringArray(forKey: SharedKey.dictationTrace) ?? [] }
    nonmutating set { self.defaults.set(newValue, forKey: SharedKey.dictationTrace) }
  }

  var keyboardTrace: [String] {
    get { self.defaults.stringArray(forKey: SharedKey.keyboardTrace) ?? [] }
    nonmutating set { self.defaults.set(newValue, forKey: SharedKey.keyboardTrace) }
  }

  var dictationCleanupOptions: DictationCleanup.Options {
    // Settled behaviour (1.25.1): dictation returns what he said, with only the light
    // end punctuation on top. Every word-changing cleanup — spoken commands, filler
    // removal, repeat collapse, Arabic tidy, digit conversion — is OFF unless he
    // explicitly turned it on; an absent value must therefore read as false for
    // those, and as true only for endPunctuation.
    DictationCleanup.Options(
      spokenCommands: self.defaults.bool(forKey: SharedKey.spokenCommandsEnabled),
      removeFillers: self.defaults.bool(forKey: SharedKey.fillerRemovalEnabled),
      collapseRepeats: self.defaults.bool(forKey: SharedKey.repeatCollapseEnabled),
      tidyArabic: self.defaults.bool(forKey: SharedKey.arabicTidyEnabled),
      westernDigits: self.defaults.bool(forKey: SharedKey.westernDigitsEnabled),
      endPunctuation: self.boolDefaultingTrue(SharedKey.endPunctuationEnabled),
    )
  }

  var dictationSoundsEnabled: Bool {
    get { self.boolDefaultingTrue(SharedKey.dictationSoundsEnabled) }
    nonmutating set { self.defaults.set(newValue, forKey: SharedKey.dictationSoundsEnabled) }
  }

  var whisperPromptBiasingEnabled: Bool {
    get { self.defaults.bool(forKey: SharedKey.whisperPromptBiasingEnabled) }
    nonmutating set { self.defaults.set(newValue, forKey: SharedKey.whisperPromptBiasingEnabled) }
  }

  /// These switches are on unless the user turned them off, so an absent value must read as true
  /// even though the shared suite has no registered defaults.
  func boolDefaultingTrue(_ key: String) -> Bool {
    guard self.defaults.object(forKey: key) != nil else { return true }
    return self.defaults.bool(forKey: key)
  }

  func isKeyboardRequestRecent(now: TimeInterval = CFAbsoluteTimeGetCurrent()) -> Bool {
    self.defaults.synchronize()
    let timestamp = self.keyboardRequestedDictationAt
    guard self.keyboardRequestedDictation, timestamp > 0 else { return false }
    return (now - timestamp) <= Self.keyboardRequestTTL
  }

  @discardableResult
  func consumeKeyboardRequestIfRecent(now: TimeInterval = CFAbsoluteTimeGetCurrent()) -> Bool {
    guard self.isKeyboardRequestRecent(now: now) else { return false }
    self.keyboardRequestedDictation = false
    self.keyboardRequestedDictationAt = 0
    self.defaults.synchronize()
    return true
  }

  func preferredLanguages(for variant: ModelVariant) -> Set<String> {
    Set(self.preferredLanguagesPerVariant[variant.rawValue] ?? [])
  }

  func setPreferredLanguages(_ languages: Set<String>, for variant: ModelVariant) {
    var dict = self.preferredLanguagesPerVariant
    if languages.isEmpty {
      dict.removeValue(forKey: variant.rawValue)
    } else {
      dict[variant.rawValue] = languages.sorted()
    }
    self.preferredLanguagesPerVariant = dict
  }

  func synchronize() {
    self.defaults.synchronize()
  }

  private static let registration: Void = UserDefaults.standard.register(defaults: [
    SharedKey.showGlobeKey: true,
    SharedKey.keyboardHapticsEnabled: true,
    SharedKey.needsInputModeSwitchKey: true,
    SharedKey.periodShortcutEnabled: true,
  ])
}
