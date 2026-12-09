import Testing

@Suite("Recommending a speech model for the languages someone dictates in")
struct SpeechModelRecommendationTests {

  @Test
  func `region and script are dropped from device identifiers`() {
    #expect(SpeechModelRecommendation.speechCode(forIdentifier: "ru-RU") == "ru")
    #expect(SpeechModelRecommendation.speechCode(forIdentifier: "zh-Hans-CN") == "zh")
    #expect(SpeechModelRecommendation.speechCode(forIdentifier: "pt-BR") == "pt")
  }

  @Test
  func `norwegian bokmål maps to the code whisper uses`() {
    #expect(SpeechModelRecommendation.speechCode(forIdentifier: "nb-NO") == "no")
    #expect(SpeechModelRecommendation.speechCode(forIdentifier: "nn-NO") == "nn")
  }

  @Test
  func `keyboards that are not languages are ignored`() {
    #expect(SpeechModelRecommendation.speechCode(forIdentifier: "mis") == nil)
    #expect(SpeechModelRecommendation.speechCode(forIdentifier: "emoji") == nil)
  }

  @Test
  func `device languages keep their order without duplicates`() {
    let codes = SpeechModelRecommendation.speechCodes(from: ["ru-RU", "en-US", "ru", "emoji", "en-GB"])
    #expect(codes == ["ru", "en"])
  }

  @Test
  func `apple arabic is always the recommendation`() {
    // 1.23.0: it is the only speech model left, whatever the device languages are.
    for languages in [["ar"], ["en"], ["ru", "ja"], []] {
      #expect(SpeechModelRecommendation.recommendedVariant(languages: languages) == .appleArabic)
    }
  }

  @Test
  func `there are no alternatives to recommend`() {
    #expect(SpeechModelRecommendation.alternatives(languages: ["ar"], excluding: .appleArabic).isEmpty)
  }

  @Test
  func `apple arabic takes no preferred languages`() {
    #expect(SpeechModelRecommendation.preferredLanguages(for: .appleArabic, from: ["ar", "en"]).isEmpty)
  }
}
