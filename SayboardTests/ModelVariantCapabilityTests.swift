import Testing

@Suite("ModelVariant.supportsLanguageSelection")
struct ModelVariantCapabilityTests {

  @Test
  func `apple arabic is the only speech variant`() {
    #expect(ModelVariant.allCases == [.appleArabic])
    #expect(ModelVariant.offered == [.appleArabic])
  }

  @Test
  func `apple arabic does not support language selection`() {
    // Apple Arabic is Arabic-only; there is nothing to select.
    #expect(!ModelVariant.appleArabic.supportsLanguageSelection)
    #expect(!ModelVariant.appleArabic.supportsTranslation)
  }

  @Test
  func `no variant supports language selection`() {
    #expect(ModelVariant.allCases.allSatisfy { !$0.supportsLanguageSelection })
  }
}
