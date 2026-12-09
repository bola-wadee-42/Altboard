# 1.25.0 — identity + typing-comfort build (branch `identity-1.25.0`, from `fix-1.24.0`)

Bola's asks for this build:

1. Rename the app to **BolaBoard** (display name, app + keyboard extension; bundle IDs unchanged).
2. App icon from his own photo (`~/workspace/user/media_library/image/me.jpg`).
3. Signature: "by Bola Wadee" — About section in the app + a small line in the keyboard tools panel.
4. Gboard-style hold-to-delete: tap = one character; hold escalates (chars → faster chars → word by word).
5. Google-style dictionary: suggestion bar + conservative autocorrect for TYPING only
   (dictation is never touched). Autocorrect toggle lives in the APP's Settings
   (per Bola's clarification), default ON, persisted in the App Group.

## Decisions / facts as they land

- Display name lives as literal strings in both Info.plists (`CFBundleDisplayName`,
  and `CFBundleName` in the app) — renaming those does not touch bundle IDs,
  target names or the App Group, so the build installs over 1.24.0 with data intact.
- Arabic wordlist: **FrequencyWords by Hermit Dave — MIT License** — the Arabic
  50k frequency list (`content/2018/ar/ar_50k.txt`), whose data comes from
  OpenSubtitles 2018. OpenSubtitles Arabic is heavy on spoken/Egyptian material:
  عايز، كده، المستشفى، دكتور are all in it; a few dialect spellings are not
  (ازاي، دلوقتي، النهاردة) — those are exactly what the learned-words store is
  for. Filtered to words made purely of Arabic letters, 2–18 characters:
  **44,006 words, 519 KB**, bundled as `Shared/arabic-words.txt` in the file's
  frequency order. MIT attribution is credited in the app's About section.
- Hold-to-delete timings (chosen, Gboard-like): tap window **0.40 s** (a press
  released inside it deletes exactly one character, on release); stage 1
  characters every **0.085 s** from 0.40 s to **1.8 s**; stage 2 characters every
  **0.045 s** from 1.8 s to **3.8 s**; stage 3 whole words (word + the space
  before it) every **0.30 s** after 3.8 s. Release stops the repeat immediately.
- **Wordlist size — Bola's condition applied (2026-12-09):** he asked for the
  list to be enlarged as much as reasonably possible ONLY if that costs no
  memory, no speed and no stability; otherwise keep it. Verdict: **kept at
  44,006 words.** Reasoning: the engine loads the list into the keyboard
  extension (Set + sorted array + frequency ranks + normalised index), so a
  bigger list grows the extension's RAM roughly in proportion — and keyboard
  extensions live under a tight system memory ceiling on a 3 GB phone. The
  only way around that (a memory-mapped on-disk index searched by byte
  offsets) would put brand-new, untestable-from-here lookup machinery and
  file I/O on the keypress path — exactly the stability/performance risk he
  said outweighs size. Beyond the top ~50k frequency words the extra entries
  are also mostly rare MSA inflections; his actual gaps (dialect spellings,
  staff names) are covered by the learned-words store instead.
- Autocorrect/suggestion toggles live in the APP's Settings → Keyboard
  (Bola's clarification — no in-keyboard control), both default ON, stored in
  the App Group (`autocorrectEnabled`, `suggestionBarEnabled`) and honoured by
  the keyboard. Learning threshold: a word counts as learned after **3**
  committed uses; keeping it in the bar or undoing a correction teaches it
  instantly.

## Commits

(appended as they land)
| 00c7178 | Rename to BolaBoard (display names in both Info.plists + InfoPlist catalogs), version 1.25.0 (36) |
| 8d8378f | App icon from Bola's photo (crop (120,5)–(560,445) of the 640×640 source → 1024×1024) |
| 977ce1a | Signature: About section credit + tools-panel signature line; wordlist credit in About |
| f279764 | Hold-to-delete stages (Shared/DeleteRepeat + DeleteKeyButton + proxy word-delete/context surface) + tests |
| 2c6440e | Suggestion bar + autocorrect + learned words (WordDictionary/LearnedWords/SuggestionEngine, bundled list, app-Settings toggles) + tests |
| fef2462 | Fix: SuggestionEngine init assigns the learned store, not the get-only accessor |
| 31dccc1 | Fix UITextChecker creation (main-actor-isolated init in the iOS 26 SDK) |
| 07240f9 | Compile fixes: scalar CharacterSet check, split frame call, proxy argument order |
| 7f2596e | Suggestion engine is @MainActor (UITextChecker's home in the iOS 26 SDK) |

## Release record (2026-12-09)

- Tests: run 48317843702 — success, **347 tests in 43 suites passed**
  (328 baseline + 8 DeleteRepeat + 13 SuggestionEngine new tests; both new
  suites ran in full — the 2-test delta vs the arithmetic is baseline
  counting, the run is fully green).
- Build IPA: run 48320695972 — success.
- IPA: 9,897,106 bytes; SHA-256
  `dc3462d9558de7f59322c4c26e5b7e24554c5fc7ec8ccd91510b0161358e8d90`.
- Published asset downloaded back: SHA-256 identical to the CI artifact. ✔
- Verified inside the IPA:
  - keyboard appex present (`SayboardKeyboard.appex`)
  - app AND appex: CFBundleDisplayName **BolaBoard**, version **1.25.0 (36)**
  - appex RequestsOpenAccess = true
  - app: background audio mode; mic + speech-recognition usage strings
  - `arabic-words.txt` present in BOTH the app and the appex bundles
  - AppIcon: the compiled icon PNG inside the IPA was decoded (CgBI) and
    pixel-compared with the committed photo icon — mean abs diff 0.0156
    (recompression noise only). It IS Bola's photo.
- Release: https://github.com/bola-wadee-42/Altboard/releases/tag/sayboard-ipa-14
