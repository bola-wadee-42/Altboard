# FEATURES_WORKLOG — 1.28.0 feature harvest (2026-12-14)

Bola asked: search all the versions/forks on GitHub for what could be added
to BolaBoard, and do it. This file records the research first, then what was
taken, what was rejected and why. Constraints honoured throughout:
Arabic/Egyptian-first; dictation end-to-end untouched; lean on iPhone SE 2
(3 GB RAM, ~50 MB extension jetsam ceiling); no GIF; no paywall; no globe
key; Gboard Arabic order exact; bundle IDs unchanged; no regression of
1.26.0 memory fixes or 1.27.0 type-on-press / clipboard-capture behaviour.

## Phase 1 — research

### Upstream and forks

- Upstream is **Altboard/Altboard** (GPL-3.0, author stanlsv). BolaBoard
  forked at **v1.14.0 (`f4e7794`, 2026-10-27)**. Upstream has had **no
  commits since** — there are no upstream fixes to harvest.
- Forks checked via GitHub compare API (all GPL-3.0):
  - `slideglide/Altboard` — 1 commit ahead: a CI workflow tweak. Nothing.
  - `Diddian/Altboard-Canto` — 445 commits ahead: a Cantonese/Chinese input
    method (stroke grid, Jyutping, swipe typing, emoji search, key-click
    sounds, conversation translation). Language-specific; its generic ideas
    (swipe, emoji search) are assessed below under other projects.
  - `Wool5443/sayboard` — 3 commits: personal IPA/iloader signing support.
    Build plumbing we already have.
  - `prodject/sayboard` — 4 commits: unsigned-IPA release workflow and
    "Support dictation without App Groups" (a fallback insertion path for
    signer installs that lose the app group). Interesting for the SideStore
    case, but it changes the dictation handoff — explicitly out of scope
    this round ("dictation end-to-end untouched"). Noted as a future
    candidate needing its own careful round.
  - `its-bash33r-here`, `ajsteiger`, `guguguyml` — behind upstream, nothing.

### Other open-source iOS keyboards surveyed

getdictus/dictus-ios (MIT), Muesli-HQ/muesli-ios (MIT),
stephancill/ios-keyboard-dictation (MIT), plotarmordev/inplace-dictation-
keyboard (MIT), peerasak-u/Wao (MIT), qirimca/Keyboard (MIT),
jokull/LyklabordApp (MIT), shubhamsinghshubham777/iBoard (Apache-2.0),
shotnine/quietkeys (FUTO Source First — ideas only, no code),
KeyboardKit/KeyboardKit (closed + Pro paywall — checklist only).

Headline finding, deliberately NOT taken this round: stephancill /
plotarmordev / Muesli record the microphone **inside the keyboard** via a
hidden WKWebView (`getUserMedia` runs in WebKit's processes), removing the
app-switch dance. That is a dictation-architecture change with real risk on
a 3 GB phone (WebKit process memory, permission behaviour, jetsam) and this
round's brief forbids touching dictation. Recorded here as the single
biggest future candidate, to be prototyped on its own if Bola wants it.

Also already present in BolaBoard, so not "new": spacebar trackpad cursor,
backspace-undoes-autocorrect, dictation cleanup toggles, clipboard history
with pinning, snippets panel, learned words, haptics toggle, size presets,
double-space period shortcut.

### Candidates assessed

| Candidate | Source | Verdict |
|---|---|---|
| Auto-capitalization + one-shot shift + caps lock (English) | table stakes (iBoard field-aware behaviour, Apache-2.0 idea) | **Taken** — shift currently stays on forever and sentence starts are manual |
| Supplementary lexicon (`UILexicon`): contact names + iOS text replacements feed suggestions, never autocorrected; shortcut expands on space | Lyklaborð roadmap (MIT idea) | **Taken** — free names/shortcuts he already set up system-wide, no Full Access needed |
| Snippet trigger expansion while typing + `{date}`/`{time}` variables | iBoard (Apache-2.0 idea); our snippets only expanded in dictation/panel | **Taken** |
| Learned next-word (bigram) suggestions after space | QırımKey n-grams (MIT idea), lean learned-only version | **Taken** — his own word pairs only, capped store, no model |
| Recent-emoji strip (learned order) | every keyboard surveyed | **Taken** — strip was a fixed list |
| More long-press variants (ا→آ, ه→ة, number-row Arabic-Indic digits) | Gboard/iBoard long-press legends (idea) | **Taken** — zero cost, Egyptian-relevant |
| Swipe-left on delete = delete previous word | Gboard / QuietKeys selection gestures (idea only) | **Taken** |
| Dictation cleanup rules / contextualStrings vocabulary | Dictus/Muesli/Wao (MIT) | Rejected this round — touches dictation, which is frozen; cleanup toggles already exist |
| WKWebView in-keyboard mic | stephancill/plotarmordev/Muesli (MIT) | Deferred — dictation architecture, own round (see above) |
| Swipe/glide typing | QırımKey SHARK2 (MIT), iBoard | Rejected — hard for Arabic joined forms/dot letters, fights type-on-press feel Bola asked for |
| Tap decoding (spatial correction) | Wao (MIT) | Rejected — tuning risk of fighting deliberate taps; autocorrect already conservative |
| Emoji Arabic keyword search | Wao CLDR (MIT) | Deferred — 1–3 MB data + panel search UI; recents strip covers most daily use |
| Arabizi transliteration mode | QırımKey transliteration (MIT idea) | Rejected — Bola types/dictates Arabic script; niche |
| Inline math, QR scan-to-type, one-handed mode, themes | QırımKey/QuietKeys/iBoard | Rejected — niche on SE 2; Scan Text already covers scanning |
| Whisper/Parakeet/LLM polish, cloud anything | Dictus/Muesli/Wao | Rejected — heavy models / paid / privacy; Apple Speech serves dictation |
| KeyboardKit dependency | KeyboardKit | Rejected — closed-source + Pro paywall |

License note: everything taken is an *idea* re-implemented cleanly in our
own code (no code copied from any surveyed repo), so no attribution
obligation arises; sources are credited here anyway. BolaBoard remains
GPL-3.0 as forked.

## Phase 2 — implemented in 1.28.0

Branch `features-1.28.0` off `fix-1.27.0`, version 1.28.0 build 41.
All new logic lives in small pure Shared types with unit tests
(`SayboardTests/Features128Tests.swift`); the layout only wires them.

1. **Shift done right** (`Shared/AutoCapitalization.swift`): one-shot
   shift, double-tap caps lock (0.35 s window, `capslock.fill` icon),
   English auto-capitalization at sentence starts honouring the host
   field's `autocapitalizationType` (none/words/sentences/allCharacters)
   via a new proxy closure. Toggle in Settings → Keyboard
   (Auto-Capitalization, default on). Arabic untouched; switching
   language clears shift.
2. **Supplementary lexicon** (`Shared/SupplementaryLexicon.swift`):
   view controller fetches `requestSupplementaryLexicon` once per
   appearance (bounded 2,000 entries); contact names join suggestions
   and are never autocorrected; text-replacement shortcuts expand on
   word commit. Engine memo invalidates when the lexicon lands.
3. **Snippet trigger expansion while typing**: finishing a word that
   matches a snippet trigger (or lexicon shortcut) expands it before
   autocorrect can touch it; immediate backspace undoes the expansion
   (without teaching the trigger as a word). `{date}`/`{time}`/
   `{datetime}` variables (`Shared/SnippetVariables.swift`, ar_EG
   formatting) expand in both trigger and panel insertion.
4. **Learned next-word prediction** (`Shared/LearnedBigrams.swift`):
   word pairs recorded on typing commits (capped 500 heads × 8
   followers, habit = seen ≥2×); after a space the strip offers up to
   3 predictions instead of the emoji strip; tapping inserts word +
   space and records the pair. Under the existing Suggestions toggle.
5. **Recent-emoji strip** (`Shared/RecentEmoji.swift`): tapped emojis
   promote to the front (persisted, cap 20), built-in favourites fill
   the rest. Strip-only state, keys never re-render for it.
6. **Long-press variants**: ا→آ, ه→ة added beside ئ/لا; number row
   hold gives Arabic-Indic digits ١–٠. Same replace-exactly-once
   machinery as 1.27.0.
7. **Swipe-left on delete** deletes the previous word immediately
   (`SwipeDelete` decision in `Shared/DeleteRepeat.swift`, 44 pt
   threshold, fires once per press, release does not also tap-delete;
   staged hold-delete unchanged).
8. **Opening state pinned to Arabic letters** (Bola's report,
   2026-12-14: switching keyboards landed on emoji first — «خليه ما
   يفتحش صفحة الإيموجي غير لما أنا أدوس على زرارها»). Cause (b) was
   real in code: panel state lived on `KeyboardState`, the extension
   process survives between appearances, and `refresh()` never reset
   it — leave the emoji panel open, dismiss, reopen, emoji page.
   `refresh()` also restored the last-swiped language from settings.
   Now `KeyboardState.resetForOpening()` runs on every refresh:
   Arabic letters, no punctuation page, no emoji/clipboard/snippets/
   tools panel, shift off (`Shared/KeyboardOpeningState.swift`, test
   pins it). Cause (a) — Apple's own Emoji keyboard in his iOS
   keyboard cycle — is his to remove in iOS Settings; BolaBoard's
   panel makes it redundant.

Not touched: dictation end-to-end, clipboard capture policy,
type-on-press, Gboard order, size presets, tools panel, signature,
1.25.1 defaults, bundle IDs, app group.

### Release record

- Tests: run 49288431804 — **371 tests in 46 suites passed, 0 failures**
  (356 baseline + 15 new; no existing test changed). One compile fix
  along the way (switch expression as function argument).
- Build: run 49292433418 success.
- Published: https://github.com/bola-wadee-42/Altboard/releases/tag/sayboard-ipa-19
- IPA `Sayboard.ipa`, 9,939,955 bytes, SHA-256
  `864a4a44bc7889e06b449cb175a0bf7135f4d5984dfb94add4ce520cb15f711e` —
  published asset downloaded back, hash matches the CI artifact.
  Verified inside: app `app.sayboard` 1.28.0 (41), appex
  `app.sayboard.keyboard` 1.28.0 (41) under PlugIns,
  `arabic-words.txt` in both.
- Branch `features-1.28.0` not merged to main, per pattern.
- Only his iPhone can verify: opening state is Arabic letters (leave
  emoji panel open, dismiss, reopen), auto-capitalization feel,
  caps-lock double-tap, contact-name suggestions, snippet trigger
  expansion, next-word predictions after a few days of pairs,
  recent-emoji order, swipe-left delete, long-press آ/ة/١.
