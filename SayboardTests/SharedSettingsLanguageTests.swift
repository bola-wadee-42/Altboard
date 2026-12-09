import Foundation
import Testing

@Suite("SharedSettings preferred languages")
struct SharedSettingsLanguageTests {

  @Test
  func `default is empty for any variant`() throws {
    let settings = try Self.makeSettings()
    #expect(settings.preferredLanguages(for: .appleArabic).isEmpty)
  }

  @Test
  func `round-trip a multi-language set`() throws {
    let settings = try Self.makeSettings()
    settings.setPreferredLanguages(["en", "ru", "cs"], for: .appleArabic)
    #expect(settings.preferredLanguages(for: .appleArabic) == ["en", "ru", "cs"])
  }

  @Test
  func `setting empty removes the entry`() throws {
    let suiteName = Self.uniqueSuiteName()
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { Self.cleanup(suiteName: suiteName) }
    let settings = SharedSettings(defaults: defaults)

    settings.setPreferredLanguages(["en"], for: .appleArabic)
    #expect(defaults.data(forKey: SharedKey.preferredLanguagesPerVariant) != nil)

    settings.setPreferredLanguages([], for: .appleArabic)
    #expect(defaults.data(forKey: SharedKey.preferredLanguagesPerVariant) == nil)
  }

  @Test
  func `a saved selection from an older build migrates to apple arabic`() throws {
    let suiteName = Self.uniqueSuiteName()
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { Self.cleanup(suiteName: suiteName) }
    // Raw values written by 1.22.0 and earlier for the removed engines.
    for legacy in ["openai_whisper-base", "openai_whisper-tiny", "parakeet-tdt-0.6b-v3", "moonshine-base-en"] {
      defaults.set(legacy, forKey: SharedKey.selectedVariant)
      #expect(SharedSettings(defaults: defaults).selectedVariant == .appleArabic)
    }
  }

  @Test
  func `overwriting replaces the set`() throws {
    let settings = try Self.makeSettings()
    settings.setPreferredLanguages(["en", "ru"], for: .appleArabic)
    settings.setPreferredLanguages(["de"], for: .appleArabic)
    #expect(settings.preferredLanguages(for: .appleArabic) == ["de"])
  }

  private static func makeSettings() throws -> SharedSettings {
    let suiteName = self.uniqueSuiteName()
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defaults.removePersistentDomain(forName: suiteName)
    return SharedSettings(defaults: defaults)
  }

  private static func uniqueSuiteName() -> String {
    "app.sayboard.tests.\(UUID().uuidString)"
  }

  private static func cleanup(suiteName: String) {
    UserDefaults().removePersistentDomain(forName: suiteName)
  }
}
