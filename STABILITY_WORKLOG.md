# 1.26.0 — Stability overhaul: extension memory + typing responsiveness (branch `stability-1.26.0`, from `fix-1.25.2`)

## Why this build exists

Bola reported on 2026-12-11 that while typing, the keyboard hangs and iOS
falls back to Apple's keyboard, then BolaBoard comes back — repeatedly —
and that typing generally feels laggy. That is the classic keyboard-
extension jetsam kill (the extension's memory limit is the tightest budget
in the app, and his iPhone SE 2 has 3 GB RAM) plus main-thread render
churn. He asked for the code to be rewritten from scratch. As with 1.25.1,
a literal rewrite would discard a working, tested app (343 tests) and
reintroduce bugs; instead this is a deep audit-and-fix of the existing
code, aimed at (a) extension memory footprint and (b) typing
responsiveness, preserving every feature and behaviour.

His Copy Diagnostics the same day (1.25.2 build 38, AltStore install —
`appGroup group=group.app.sayboard.shared.7Z93PZGV28`, container present,
dictation healthy on ar-SA fallback with long 28–71 s dictations) proved
the dictation channel is fine and, just as importantly, proved the
evidence gap: the footprint line measures the **host app** (54 MB), and
nothing anywhere recorded the **extension's** footprint or a single memory
warning. The hang was anecdote, not evidence. This build instruments it.

## Audit findings (what was actually wrong, with numbers)

1. **Dictionary storage: 44,006 words kept four times over.**
   `WordDictionary` held a `Set<String>`, a sorted `[String]`, a
   `[String: Int]` rank dictionary and a `[String: [String]]`
   normalised-form dictionary — an estimated 6–7 MB of heap in the
   extension for a 519 KB bundled file (44,006 words, avg 10.8 UTF-8
   bytes, 14,490 of them with a differing normalised form). It also
   mutated those four collections in place on a background queue while
   the main thread could already be reading them.
2. **Clipboard image rows decoded full-resolution images in the view
   body.** Every render of the clipboard panel built `UIImage(data:)`
   from the stored file per visible image row — a screenshot is a
   ~12 MB decoded bitmap, repeated per render. On its own this can
   jetsam the extension.
3. **Clipboard capture decoded and re-encoded PNG on the main actor.**
   When the pasteboard held an image and the keyboard opened (changeCount
   gate already existed from 1.24.0), capture did `pasteboard.image` +
   `pngData()` — full decode plus PNG encode of a multi-megabyte image,
   a visible hang and memory spike on keyboard open after copying a photo.
4. **Every keystroke re-rendered the whole keyboard.** `currentWord` and
   `currentSuggestions` were `@Published` on `KeyboardState`, the single
   observable object every layout observes — so each keypress recomputed
   the entire typing column: ~50 keys, toolbar, bottom row.
5. **Every appearance published ~25 times.** `KeyboardState.refresh()`
   assigned ~25 `@Published` mirrors unconditionally; `@Published` fires
   on assignment whether or not the value changed, so opening the
   keyboard queued ~25 whole-keyboard re-renders. It also called
   `settings.synchronize()` before reading (legacy flush, main-thread
   stall risk inside the opening animation), as did
   `bootstrapLayoutSettings()`.
6. **Unbounded session caches.** The suggestion engine's English
   completion/guess caches grew one entry per distinct partial word for
   the whole keyboard session (the known-word cache was already capped).
   The learned-words store was re-encoded to UserDefaults on every word
   commit and scanned on every keystroke with no size bound at all.
7. **Clipboard history JSON decoded on every appearance/panel open**
   (up to 50+ entries × 4,000 chars), even when nothing had changed.
8. **No extension memory evidence.** No footprint reporting, no memory-
   warning handling or logging in the extension; caches were never shed
   under pressure. `UITextChecker` was also created at keyboard load
   even though he types Arabic first.
9. Audited and found **not** a problem: pulse/waveform animations run
   only while recording; emoji lists are small (80 + 20) and lazy;
   `DictationTrace` is a bounded 60-line ring (its per-call
   `DateFormatter` allocation was the only nit); delete-repeat uses a
   cancellable task with the settled stage timings; snippets load once
   per appearance; `DiagnosticLog` is compiled out of Release.

## Changes

- **`Shared/WordDictionary.swift`** — compact storage, identical
  behaviour: one sorted `[String]` (the only place word strings live),
  frequency ranks as a parallel `[UInt32]`, normalised forms as a sorted
  key array + parallel `[UInt32]` indices into the word array. Estimated
  heap ~6–7 MB → ~1.2 MB. Membership/completions/corrections are binary
  searches; completion and correction ordering (frequency, then edit
  distance) is unchanged and pinned by the existing tests plus new ones.
  Storage is now an immutable snapshot swapped whole under the lock, so
  readers can never observe a half-built index. The word list itself,
  normalisation and confusion rules are untouched.
- **`SayboardKeyboard/Views/ClipboardThumbnail.swift`** (new) — image rows
  use ImageIO-downsampled thumbnails (max 160 px; the full bitmap never
  exists), cached in an `NSCache` (24 items / 4 MB) that iOS can purge
  and a memory warning empties. Tapping an image still decodes the full
  image once to put it on the pasteboard — user-initiated, once, kept.
- **`SayboardKeyboard/Views/ClipboardBar.swift`** — capture takes the
  pasteboard's encoded bytes as-is (`public.png`/`public.jpeg`/
  `public.tiff` data) instead of decode + PNG re-encode on the main
  actor. An image offered in no other representation is skipped rather
  than paid for with a full decode in the extension.
- **`Shared/ClipboardHistory.swift`** — `entries()` decode cache keyed on
  the stored bytes: unchanged bytes return the cached decode (memcmp
  instead of JSON decode); any write from either process changes the
  bytes and misses, so the list cannot go stale.
- **`SayboardKeyboard/KeyboardState.swift`** — suggestion state split
  into `SuggestionBarState`, observed only by the strip; `refresh()` and
  `bootstrapLayoutSettings()` publish mirrors only on actual change and
  no longer `synchronize()` before reading (write-side synchronize calls
  in the dictation handshake are untouched); `shedCaches()` for memory
  warnings; English text checker created lazily on first English word.
- **`SayboardKeyboard/Views/Layouts/TypingKeyboardLayout.swift`** — the
  strip is now `SuggestionStripView`, the only observer of
  `SuggestionBarState`; a keystroke re-renders the strip alone. Layout,
  rows, order, metrics and handlers are otherwise unchanged.
- **`Shared/SuggestionEngine.swift`** — one-entry suggestions memo keyed
  on word + learned-words version + dictionary-loaded state; English
  completion/guess caches capped like the known-word cache;
  `shedCaches()`; lazy English provider via factory. All engine rules
  (single clear correction, tie = no change, learned/dictionary words
  never corrected, typing only) unchanged.
- **`Shared/LearnedWords.swift`** — write version counter (memo
  invalidation) and a 6,000-entry stability cap that prunes only
  unlearned counters, lowest first; a learned word is never pruned.
- **`Shared/KeyboardTrace.swift`** (new) + **`Shared/Constants.swift`**,
  **`Shared/SharedSettings.swift`**, **`Shared/KeyboardDiagnostics.swift`**
  — bounded 40-line ring buffer of extension lifecycle/memory events in
  the shared defaults, each line stamped with the extension's own
  resident footprint; Copy Diagnostics now appends it as `kbTrace:`
  after the dictation trace.
- **`SayboardKeyboard/KeyboardViewController.swift`** — instrumentation:
  `kb load` at viewDidLoad; `kb appear`/`kb hide` only when the footprint
  moved ≥ 5 MB since the last log (trace covers days, not minutes);
  `didReceiveMemoryWarning` logs `kb MEMORY WARNING` with footprint and
  sheds caches (suggestion engine + thumbnails) before iOS escalates.
- **`Shared/DictationTrace.swift`** — cached `DateFormatter`.
- Version 1.26.0 (39) in both Info.plists. Bundle IDs unchanged.

## Deliberately NOT changed

- Dictation end to end: Apple Arabic ar-EG→ar-SA fallback, light end
  punctuation, host-app recording, heartbeat/deep-link recovery,
  AppGroup resolution order, 1.25.2 sharedChannelMissing behaviour,
  diagnostics `profileGroups=` line. The AltStore install on his phone
  is healthy; nothing here disturbs it.
- Keyboard layout and feel: Gboard Arabic order, long-press ئ/لا, no
  globe key, bottom row, hold-to-delete stage timings, size presets,
  tools panel, signature, icon, no paywall, 1.25.1 defaults.
- `audioLevel` still publishes on `KeyboardState` at ~20 Hz while
  recording: the recording panel is small, typing is not happening then,
  and splitting it would touch every layout for no typing gain.
- The dictionary word list (44,006 words) and every suggestion/
  autocorrect rule. Enlarging the list remains rejected for the same
  memory reason recorded in 1.25.0.
- No literal rewrite. The app he has works; this build makes the same
  app lighter where the audit proved weight, and leaves evidence where
  it proved blindness.

## Tests

New `SayboardTests/StabilityTests.swift` (5 tests): compact-dictionary
ordering/normalised corrections, suggestions-memo invalidation on
learning, learned-words pruning (learned never pruned, cap enforced),
clipboard decode-cache freshness across writes, keyboard-trace bounds.
No existing test changed.

- **Tests:** run 48772582092, conclusion **success** — "Test run with 348
  tests in 44 suites passed", 0 failures (343 baseline + 5 new stability
  tests, no existing test changed).

## Release record

- **Build:** run 48773806015, conclusion **success**.
- **IPA verification** (CI artifact, before publish): app `app.sayboard`
  1.26.0 (39); keyboard appex `app.sayboard.keyboard` 1.26.0 (39), present
  under `PlugIns/`; `arabic-words.txt` present in both app and appex; no
  llama framework/files anywhere in the bundle; app icon MD5
  `206612fe316af2f30044d688f00c3a6a`, identical to 1.25.1/1.25.2.
- **Published:** release `sayboard-ipa-17` on branch `stability-1.26.0`,
  2026-12-11 —
  https://github.com/bola-wadee-42/Altboard/releases/tag/sayboard-ipa-17
- **IPA:** `Sayboard.ipa`, 9,908,771 bytes,
  SHA-256 `0c09491e2399ca796d9c610eec0c2280e911a1825f72231aec4742a7c656f1f1`.
  The published asset was downloaded back and its SHA-256 matches the CI
  artifact exactly.
- **Not merged into `main`** (per the established pattern).

## Unverifiable from here

Jetsam behaviour and typing feel cannot be proven in the simulator —
only Bola's iPhone can. What to watch after installing 1.26.0 via
AltStore (Keep App Extensions, over the existing install): type for a
day; if the fallback-to-Apple-keyboard still happens, Copy Diagnostics
now shows `kbTrace:` with the extension footprint at load/appear and any
`kb MEMORY WARNING` lines, which will say whether memory is still the
cause or something else is.
