import Testing

@Suite("ModelVariant.catalogRank")
struct ModelVariantRankingTests {

  @Test
  func `the catalog holds exactly one variant`() {
    #expect(ModelVariant.allCases.count == 1)
    #expect(ModelVariant.allCases.first == .appleArabic)
  }

  @Test
  func `no two variants share a rank`() {
    let ranks = ModelVariant.allCases.map(\.catalogRank)
    #expect(Set(ranks).count == ranks.count)
  }

  @Test
  func `apple arabic is recommended and needs no download`() {
    #expect(ModelVariant.appleArabic.isRecommended)
    #expect(ModelVariant.appleArabic.downloadSizeMB == 0)
  }
}
