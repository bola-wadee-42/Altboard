import Foundation

enum AppGroup {
  /// The App Group this build uses. Sideloading tools such as AltStore and SideStore rewrite the
  /// group name per Apple ID. AltStore lists the real names under ALTAppGroups in Info.plist;
  /// SideStore does not, so the embedded provisioning profile is the next source — it is the
  /// one place the signer wrote the groups it actually entitled. Fall back to the hard-coded
  /// name last. A `let` keeps it Sendable under Swift 6.
  static let identifier: String = resolveIdentifier()

  private static let altGroups: [String] = Bundle.main.infoDictionary?["ALTAppGroups"] as? [String] ?? []

  /// The application groups in this bundle's own embedded provisioning profile (the app and
  /// the keyboard extension each carry their own profile when sideloaded).
  static let profileGroups: [String] = loadProfileGroups()

  private static func resolveIdentifier() -> String {
    let base = "group.app.sayboard.shared"
    // Sideloading tools rewrite app group identifiers to include the signing team, so the names
    // no longer start with ours: AltStore/SideStore turn group.app.sayboard.shared into
    // something like group.ABCDE12345.group.app.sayboard.shared. Take an exact match first,
    // then any group that still mentions sayboard, then whatever was listed.
    if let resolved = pickGroup(from: self.altGroups, base: base, caseInsensitive: false) {
      return resolved
    }
    if let resolved = pickGroup(from: self.profileGroups, base: base, caseInsensitive: true) {
      return resolved
    }
    return base
  }

  private static func pickGroup(from groups: [String], base: String, caseInsensitive: Bool) -> String? {
    guard !groups.isEmpty else { return nil }
    if let exact = groups.first(where: { $0 == base }) { return exact }
    if let named = groups.first(where: {
      caseInsensitive ? $0.lowercased().contains("sayboard") : $0.contains("sayboard")
    }) {
      return named
    }
    return groups[0]
  }

  private static func loadProfileGroups() -> [String] {
    guard
      let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
      let data = try? Data(contentsOf: url)
    else {
      return []
    }
    return self.parseProfileGroups(from: data)
  }

  /// Extracts the `application-groups` entitlement from a `.mobileprovision` blob. The file is
  /// a CMS signature wrapped around an XML plist: slice the plist out, parse it, and read
  /// Entitlements → application-groups. Pure and total: malformed input yields an empty array.
  static func parseProfileGroups(from data: Data) -> [String] {
    // Lossy decoding never fails; the plist itself is plain ASCII, so the markers survive
    // whatever binary the CMS wrapper carries around them.
    let text = String(decoding: data, as: UTF8.self)
    guard
      let start = text.range(of: "<?xml"),
      let end = text.range(of: "</plist>", options: .backwards),
      end.upperBound > start.lowerBound
    else {
      return []
    }
    let xml = String(text[start.lowerBound..<end.upperBound])
    guard
      let xmlData = xml.data(using: .utf8),
      let plist = try? PropertyListSerialization.propertyList(from: xmlData, format: nil),
      let dict = plist as? [String: Any],
      let entitlements = dict["Entitlements"] as? [String: Any],
      let groups = entitlements["application-groups"] as? [String]
    else {
      return []
    }
    return groups
  }

  /// One-line state for the in-app diagnostics screen.
  static var diagnosticsSummary: String {
    let listed = self.altGroups.isEmpty ? "none" : self.altGroups.joined(separator: ",")
    let profile = self.profileGroups.isEmpty ? "none" : self.profileGroups.joined(separator: ",")
    let container = containerURL?.path ?? "nil"
    return "group=\(identifier) container=\(container) altGroups=\(listed) profileGroups=\(profile)"
  }

  static var containerURL: URL? {
    FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier)
  }

  static var sharedDefaults: UserDefaults? {
    UserDefaults(suiteName: identifier)
  }
}

enum DeepLink {
  static let scheme = "sayboard"
  static let dictateHost = "dictate"
  static let stopHost = "stop"
  static let settingsHost = "settings"
  static let modelsHost = "models"
  static let setupMicHost = "setup-mic"
  static let unlockHost = "unlock"
  static let scanHost = "scan"

  static var dictateURL: URL? {
    URL(string: "\(scheme)://\(dictateHost)")
  }

  static var settingsURL: URL? {
    URL(string: "\(scheme)://\(settingsHost)")
  }

  static var modelsURL: URL? {
    URL(string: "\(scheme)://\(modelsHost)")
  }

  static var setupMicURL: URL? {
    URL(string: "\(scheme)://\(setupMicHost)")
  }

  static var unlockURL: URL? {
    URL(string: "\(scheme)://\(unlockHost)")
  }

  static var scanURL: URL? {
    URL(string: "\(scheme)://\(scanHost)")
  }
}

enum SharedKey {
  static let transcribedText = "transcribedText"
  static let lastDictationOutcome = "lastDictationOutcome"
  static let isRecording = "isRecording"
  static let selectedVariant = "selectedVariant"
  static let keyboardRequestedDictation = "keyboardRequestedDictation"
  static let keyboardRequestedDictationAt = "keyboardRequestedDictationAt"
  static let appLanguage = "appLanguage"
  static let retentionPolicy = "retentionPolicy"
  static let isSessionActive = "isSessionActive"
  static let mainAppHeartbeat = "mainAppHeartbeat"
  static let sessionAutoStopPolicy = "sessionAutoStopPolicy"
  static let whisperKitModelPath = "whisperKitModelPath"
  static let hostBundleId = "hostBundleId"
  static let canResolveHostApplication = "canResolveHostApplication"
  static let hostPid = "hostPid"
  static let hostPidVersion = "hostPidVersion"
  static let rememberedHostsByProcess = "rememberedHostsByProcess"
  static let downloadInProgressVariants = "downloadInProgressVariants"
  static let downloadStartedAt = "downloadStartedAt"
  static let preferredLanguagesPerVariant = "preferredLanguagesPerVariant"
  static let hasUsableModel = "hasUsableModel"
  static let audioLevel = "audioLevel"
  static let isMicrophoneAuthorized = "isMicrophoneAuthorized"
  static let hasCompletedOnboarding = "hasCompletedOnboarding"
  static let onboardingRecord = "onboardingRecord"
  static let onboardingPracticePid = "onboardingPracticePid"
  static let onboardingPracticeAt = "onboardingPracticeAt"
  static let micHintDismissed = "micHintDismissed"
  static let hasFullAccess = "hasFullAccess"
  static let isModelLoading = "isModelLoading"
  static let hasPreparedModelOnce = "hasPreparedModelOnce"
  static let useCustomSpaceBar = "useCustomSpaceBar"
  static let isTranslationMode = "isTranslationMode"
  static let appWritingStyles = "appWritingStyles"
  static let defaultWritingStyle = "defaultWritingStyle"
  static let selectedLLMVariant = "selectedLLMVariant"
  static let hasUsableLLMModel = "hasUsableLLMModel"
  static let llmDownloadInProgressVariants = "llmDownloadInProgressVariants"
  static let completedLLMUpgradeFrom = "completedLLMUpgradeFrom"
  static let declinedLLMUpgrades = "declinedLLMUpgrades"
  static let isLLMProcessing = "isLLMProcessing"
  static let llmEnabled = "llmEnabled"
  static let defaultLLMAction = "defaultLLMAction"
  static let defaultLLMActionSelection = "defaultLLMActionSelection"
  static let llmCustomPrompts = "llmCustomPrompts"
  static let longPressLLMAction = "longPressLLMAction"
  static let disabledLLMActions = "disabledLLMActions"
  static let snippets = "snippets"
  static let dictationSessionToken = "dictationSessionToken"
  static let dictationDiscardRequested = "dictationDiscardRequested"
  static let showGlobeKey = "showGlobeKey"
  static let needsInputModeSwitchKey = "needsInputModeSwitchKey"
  static let alsoCopyToClipboard = "alsoCopyToClipboard"
  static let keyboardKind = "keyboardKind"
  static let keyboardSizeScale = "keyboardSizeScale"
  static let scanRequested = "scanRequested"
  static let keyboardHapticsEnabled = "keyboardHapticsEnabled"
  static let periodShortcutEnabled = "periodShortcutEnabled"
  static let entitlementStatus = "entitlementStatus"
  static let entitlementEnvironment = "entitlementEnvironment"
  static let freeWordsUsed = "freeWordsUsed"
  static let spokenCommandsEnabled = "spokenCommandsEnabled"
  static let endPunctuationEnabled = "endPunctuationEnabled"
  static let fillerRemovalEnabled = "fillerRemovalEnabled"
  static let repeatCollapseEnabled = "repeatCollapseEnabled"
  static let arabicTidyEnabled = "arabicTidyEnabled"
  static let westernDigitsEnabled = "westernDigitsEnabled"
  static let dictationSoundsEnabled = "dictationSoundsEnabled"
  static let whisperPromptBiasingEnabled = "whisperPromptBiasingEnabled"
  static let lastDictationError = "lastDictationError"
  static let dictationTrace = "dictationTrace"
  static let keyboardTrace = "keyboardTrace"
  static let typingLanguage = "typingLanguage"
  static let typingModeEnabled = "typingModeEnabled"
  static let autocorrectEnabled = "autocorrectEnabled"
  static let suggestionBarEnabled = "suggestionBarEnabled"
  static let clipboardAutoCaptureEnabled = "clipboardAutoCaptureEnabled"
  static let learnedWords = "learnedWords"
  static let learnedBigrams = "learnedBigrams"
  static let recentEmoji = "recentEmoji"
  static let autoCapitalizationEnabled = "autoCapitalizationEnabled"
  static let modelLoaded = "modelLoaded"
  static let inKeyboardDictationEnabled = "inKeyboardDictationEnabled"
  static let inKeyboardAttachMarker = "inKeyboardAttachMarker"
  static let inKeyboardCrashLatched = "inKeyboardCrashLatched"
  static let inKeyboardCaptureFailedLatched = "inKeyboardCaptureFailedLatched"
  static let inKeyboardPendingOutcome = "inKeyboardPendingOutcome"
  static let inKeyboardDiagnostics = "inKeyboardDiagnostics"
}

enum HistoryRetentionPolicy: String, CaseIterable, Sendable {
  case never
  case last5
  case last25
  case last50
  case last100
  case last500
  case past24Hours
  case pastWeek
  case pastMonth
  case forever

  var displayNameKey: String {
    switch self {
    case .never: "Never"
    case .last5: "Last 5 recordings"
    case .last25: "Last 25 recordings"
    case .last50: "Last 50 recordings"
    case .last100: "Last 100 recordings"
    case .last500: "Last 500 recordings"
    case .past24Hours: "Past 24 hours"
    case .pastWeek: "Past week"
    case .pastMonth: "Past month"
    case .forever: "Forever"
    }
  }

  var shortDisplayNameKey: String {
    switch self {
    case .never: "Never"
    case .last5: "Last 5"
    case .last25: "Last 25"
    case .last50: "Last 50"
    case .last100: "Last 100"
    case .last500: "Last 500"
    case .past24Hours: "24 hours"
    case .pastWeek: "1 week"
    case .pastMonth: "1 month"
    case .forever: "Forever"
    }
  }
}

enum DarwinNotificationName {
  static let transcriptionReady = "app.sayboard.transcriptionReady"
  static let dictationStarted = "app.sayboard.dictationStarted"
  static let dictationStopped = "app.sayboard.dictationStopped"
  static let requestStartDictation = "app.sayboard.requestStartDictation"
  static let requestStopDictation = "app.sayboard.requestStopDictation"
  static let sessionStarted = "app.sayboard.sessionStarted"
  static let sessionEnded = "app.sayboard.sessionEnded"
  static let requestSessionStatus = "app.sayboard.requestSessionStatus"
  static let fullAccessChanged = "app.sayboard.fullAccessChanged"
  static let modelLoadingFailed = "app.sayboard.modelLoadingFailed"
  static let requestLLMProcessing = "app.sayboard.requestLLMProcessing"
  static let llmProcessingStarted = "app.sayboard.llmProcessingStarted"
  static let llmProcessingComplete = "app.sayboard.llmProcessingComplete"
  static let llmProcessingFailed = "app.sayboard.llmProcessingFailed"
  static let dictationLockChanged = "app.sayboard.dictationLockChanged"
  static let keyboardShownInPractice = "app.sayboard.keyboardShownInPractice"
}

enum SessionAutoStopPolicy: String, CaseIterable, Sendable {
  case never
  case fiveMinutes
  case fifteenMinutes
  case thirtyMinutes
  case oneHour
  case twoHours
  case fourHours
  case eightHours
  case twelveHours

  var displayNameKey: String {
    switch self {
    case .never: "Never"
    case .fiveMinutes: "5 minutes"
    case .fifteenMinutes: "15 minutes"
    case .thirtyMinutes: "30 minutes"
    case .oneHour: "1 hour"
    case .twoHours: "2 hours"
    case .fourHours: "4 hours"
    case .eightHours: "8 hours"
    case .twelveHours: "12 hours"
    }
  }

  var timeoutSeconds: TimeInterval? {
    switch self {
    case .never: nil
    case .fiveMinutes: 300
    case .fifteenMinutes: 900
    case .thirtyMinutes: 1_800
    case .oneHour: 3_600
    case .twoHours: 7_200
    case .fourHours: 14_400
    case .eightHours: 28_800
    case .twelveHours: 43_200
    }
  }
}

extension Notification.Name {
  static let appLanguageChangeRequested = Notification.Name("app.sayboard.appLanguageChangeRequested")
  static let dictationFailedNoModel = Notification.Name("app.sayboard.dictationFailedNoModel")
  static let dictationFailedNoMic = Notification.Name("app.sayboard.dictationFailedNoMic")
  static let purchaseScreenRequested = Notification.Name("app.sayboard.purchaseScreenRequested")
}

enum AppLanguageConfig {

  static let supported: Set = [
    "en",
    "ru",
    "bg",
    "cs",
    "da",
    "de",
    "el",
    "es",
    "et",
    "fi",
    "fr",
    "hi",
    "hr",
    "hu",
    "it",
    "ja",
    "ko",
    "lt",
    "lv",
    "nl",
    "no",
    "pl",
    "pt",
    "ro",
    "sk",
    "sl",
    "sv",
    "tr",
    "uk",
    "zh",
  ]
  static let fallback = "en"

  static func resolveLanguage(from preferredLanguages: [String]) -> String {
    let systemLanguage = preferredLanguages.first
      .flatMap { Locale(identifier: $0).language.languageCode?.identifier }
      ?? self.fallback
    let appLanguage = self.systemLanguageAliases[systemLanguage] ?? systemLanguage
    return self.supported.contains(appLanguage) ? appLanguage : self.fallback
  }

  private static let systemLanguageAliases = ["nb": "no", "nn": "no"]

}

enum AnimationSpeed {
  static let globalMultiplier: Float = 1.5
}
