import Foundation
import Testing

/// 1.27.0 fix round, from Bola's two reports on 2026-12-14:
///
/// 1. The iOS "Allow Paste" prompt appeared again and again, because
///    clipboard capture read the pasteboard on every keyboard
///    appearance. Capture now runs on his explicit action (clipboard
///    button / panel open), and on appearance only with the
///    «حفظ الحافظة تلقائيًا» setting on (default off).
/// 2. Characters typed on finger-lift; he wants them on touch-down.
///    CharacterKeyPress is the state machine behind that: insert on
///    press, long-press variant replaces exactly once, release never
///    inserts, and rollover (a second key pressed while the first is
///    held) can never make a replacement delete the wrong character.
@Suite("Type on press + clipboard capture (1.27.0)")
@MainActor
struct KeyPressAndClipboardTests {

  // MARK: - Type on press

  @Test
  func `character inserts on touch-down and release inserts nothing`() {
    var press = CharacterKeyPress()
    #expect(press.press(generation: 1) == .insertBase)
    #expect(press.release() == .none)
  }

  @Test
  func `long-press variant replaces the base character exactly once`() {
    var press = CharacterKeyPress()
    #expect(press.press(generation: 1) == .insertBase)
    #expect(press.longPressFired(hasVariant: true, currentGeneration: 1) == .replaceWithVariant)
    // Timer firing again (or a second hold) must not replace twice.
    #expect(press.longPressFired(hasVariant: true, currentGeneration: 1) == .none)
    // Releasing after the variant must not insert the base character.
    #expect(press.release() == .none)
  }

  @Test
  func `rollover supersedes a held key so its variant cannot delete the wrong character`() {
    let coordinator = KeyPressCoordinator()
    var first = CharacterKeyPress()
    var second = CharacterKeyPress()

    // First thumb down on ي, second thumb down on another key before
    // the first lifts: both insert, in press order.
    #expect(first.press(generation: coordinator.nextGeneration()) == .insertBase)
    #expect(second.press(generation: coordinator.nextGeneration()) == .insertBase)

    // The first key's long-press timer fires late: it must NOT replace,
    // because the character before the caret is now the second key's.
    #expect(
      first.longPressFired(hasVariant: true, currentGeneration: coordinator.currentGeneration)
        == .none,
    )
    // The second key is still current, so its own variant may replace.
    #expect(
      second.longPressFired(hasVariant: true, currentGeneration: coordinator.currentGeneration)
        == .replaceWithVariant,
    )
    #expect(first.release() == .none)
    #expect(second.release() == .none)
  }

  @Test
  func `a space or delete press also supersedes a held key`() {
    let coordinator = KeyPressCoordinator()
    var press = CharacterKeyPress()
    #expect(press.press(generation: coordinator.nextGeneration()) == .insertBase)
    // Space/return/delete/suggestion/emoji insertions bump the
    // generation the same way (noteTextChange in the layout).
    coordinator.nextGeneration()
    #expect(
      press.longPressFired(hasVariant: true, currentGeneration: coordinator.currentGeneration)
        == .none,
    )
  }

  @Test
  func `long-press without a variant, or after release, does nothing`() {
    var press = CharacterKeyPress()
    #expect(press.press(generation: 1) == .insertBase)
    #expect(press.longPressFired(hasVariant: false, currentGeneration: 1) == .none)
    #expect(press.release() == .none)
    // A timer that fires after the finger already lifted.
    #expect(press.longPressFired(hasVariant: true, currentGeneration: 1) == .none)
  }

  @Test
  func `the same key can be pressed again after release`() {
    let coordinator = KeyPressCoordinator()
    var press = CharacterKeyPress()
    #expect(press.press(generation: coordinator.nextGeneration()) == .insertBase)
    #expect(
      press.longPressFired(hasVariant: true, currentGeneration: coordinator.currentGeneration)
        == .replaceWithVariant,
    )
    #expect(press.release() == .none)
    // Next press starts clean: base inserts, variant may fire again.
    #expect(press.press(generation: coordinator.nextGeneration()) == .insertBase)
    #expect(
      press.longPressFired(hasVariant: true, currentGeneration: coordinator.currentGeneration)
        == .replaceWithVariant,
    )
  }

  // MARK: - Clipboard capture policy

  @Test
  func `clipboard capture runs on explicit action, and on appearance only with auto-capture on`() {
    // Default (auto-capture off): opening the keyboard must not read
    // the pasteboard — that read is the "Allow Paste" prompt he kept
    // seeing. Opening the clipboard panel himself captures.
    #expect(!ClipboardCapturePolicy.shouldCapture(autoCaptureEnabled: false, explicitAction: false))
    #expect(ClipboardCapturePolicy.shouldCapture(autoCaptureEnabled: false, explicitAction: true))
    // Auto-capture on restores capture-on-open for anyone who prefers it.
    #expect(ClipboardCapturePolicy.shouldCapture(autoCaptureEnabled: true, explicitAction: false))
    #expect(ClipboardCapturePolicy.shouldCapture(autoCaptureEnabled: true, explicitAction: true))
  }

  @Test
  func `clipboard auto-capture defaults off and round-trips`() throws {
    let defaults = try #require(UserDefaults(suiteName: "key-press-clipboard-tests-\(UUID().uuidString)"))
    let settings = SharedSettings(defaults: defaults)
    #expect(!settings.clipboardAutoCaptureEnabled)
    settings.clipboardAutoCaptureEnabled = true
    #expect(settings.clipboardAutoCaptureEnabled)
    settings.clipboardAutoCaptureEnabled = false
    #expect(!settings.clipboardAutoCaptureEnabled)
  }
}
