import Foundation

enum STTEngine: String, Codable, Sendable {
  case appleSpeech

  var sectionTitle: String {
    switch self {
    case .appleSpeech: "Apple"
    }
  }
}

/// Altboard's only speech model: Apple's on-device Arabic recogniser. The Whisper, Parakeet
/// and Moonshine models that Sayboard offered were removed in 1.23.0 at Bola's request —
/// Apple Arabic is the only engine that worked for him in Arabic and English, and the rest
/// only cost size, downloads and broken-model failures. A saved selection from an older
/// build no longer decodes to a case here, and `SharedSettings.selectedVariant` falls back
/// to `appleArabic`, so old installs migrate instead of breaking.
enum ModelVariant: String, CaseIterable, Identifiable, Codable, Sendable {
  case appleArabic = "apple-speech-ar"

  var id: String {
    rawValue
  }

  static let offered: [ModelVariant] = [.appleArabic]

  var engine: STTEngine {
    .appleSpeech
  }

  var displayName: String {
    "Apple Arabic"
  }

  var descriptionKey: String {
    """
    Arabic dictation with iOS's own on-device recogniser. Nothing to download, \
    works offline, and it is the lightest way to dictate Arabic on a small phone.
    """
  }

  var downloadSizeMB: Int {
    0
  }

  var ramRequirementMB: Int {
    120
  }

  var accuracy: Double {
    0.62
  }

  var speed: Double {
    0.95
  }

  var catalogRank: Double {
    self.accuracy * Self.accuracyWeight + self.speed * (1 - Self.accuracyWeight)
  }

  var isRecommended: Bool {
    true
  }

  var minimumDeviceMemoryMB: Int? {
    nil
  }

  var isSupportedOnCurrentDevice: Bool {
    ProcessInfo.processInfo.physicalMemory >= self.ramRequirementMB.megabytesInBytes
  }

  var supportedLanguages: Set<String> {
    SpeechLanguages.arabicOnly
  }

  var languageTagKey: String {
    "Arabic"
  }

  var supportsTranslation: Bool {
    false
  }

  var supportsLanguageSelection: Bool {
    false
  }

  func specializesForNeuralEngine(
    neuralEngineBlocked: Bool = OperatingSystem.isBackgroundNeuralEngineBlocked
  ) -> Bool {
    false
  }

  func formattedDownloadSize(locale: Locale = .current) -> String {
    self.downloadSizeMB.formattedAsBytes(locale: locale)
  }

  func formattedRAM(locale: Locale = .current) -> String {
    self.ramRequirementMB.formattedAsBytes(locale: locale)
  }

  private static let accuracyWeight = 0.7

}

extension Int {

  var megabytesInBytes: UInt64 {
    UInt64(self) * 1_000_000
  }

  func formattedAsBytes(locale: Locale = .current) -> String {
    Int64(self.megabytesInBytes).formatted(.byteCount(style: .file).locale(locale))
  }
}

enum ModelDownloadState: Equatable, Sendable {
  case notDownloaded
  case downloading(progress: Double)
  case downloaded
  case error(message: LocalizedStringResource)

  var errorMessage: LocalizedStringResource? {
    guard case .error(let message) = self else { return nil }
    return message
  }
}

enum ModelServer {
  static let baseURL = "https://models.sayboard.app"
  static let manifestPath = "/manifest.json"
  static let manifestURL = "\(baseURL)\(manifestPath)"
}
