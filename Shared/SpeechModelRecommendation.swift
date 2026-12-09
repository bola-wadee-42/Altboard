import Foundation

/// With Apple Arabic as the only speech model (1.23.0), recommendation is trivial: it is
/// always the recommended variant and there are no alternatives. Kept as a type because
/// onboarding and setup code ask it which model to prepare.
enum SpeechModelRecommendation {

  static func speechCode(forIdentifier identifier: String) -> String? {
    guard let base = Locale(identifier: identifier).language.languageCode?.identifier else { return nil }
    let code = self.whisperAliases[base] ?? base
    return SpeechLanguages.all.contains(code) ? code : nil
  }

  static func speechCodes(from identifiers: [String]) -> [String] {
    var seen = Set<String>()
    return identifiers.compactMap(self.speechCode(forIdentifier:)).filter { seen.insert($0).inserted }
  }

  static func recommendedVariant(
    languages _: [String],
    isSupported _: (ModelVariant) -> Bool = { $0.isSupportedOnCurrentDevice },
  ) -> ModelVariant {
    .appleArabic
  }

  static func alternatives(
    languages _: [String],
    excluding _: ModelVariant,
    isSupported _: (ModelVariant) -> Bool = { $0.isSupportedOnCurrentDevice },
  ) -> [ModelVariant] {
    []
  }

  static func preferredLanguages(for variant: ModelVariant, from languages: [String]) -> Set<String> {
    guard variant.supportsLanguageSelection else { return [] }
    return Set(languages).intersection(variant.supportedLanguages)
  }

  private static let whisperAliases = ["nb": "no", "jv": "jw", "fil": "tl"]
}
