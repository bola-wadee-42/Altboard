import Testing

@Suite("ModelVariant.specializesForNeuralEngine")
struct ModelVariantNeuralEngineTests {

  @Test
  func `apple arabic never specializes for the neural engine`() {
    // Apple's recogniser manages its own hardware; the app never picks a compute plan for it.
    #expect(!ModelVariant.appleArabic.specializesForNeuralEngine(neuralEngineBlocked: false))
    #expect(!ModelVariant.appleArabic.specializesForNeuralEngine(neuralEngineBlocked: true))
  }
}
