# BolaBoard

A personal voice-and-typing keyboard for iPhone, built for natural Egyptian Arabic
dictation. You speak the way you talk; BolaBoard types what you said — with only
light end punctuation (`؟` `.` `،`) added, never a rewrite.

BolaBoard is a sideloaded build (AltStore / SideStore with a free Apple ID). There
is no account, no server, no subscription, and dictation never locks.

## What it does

- **Arabic dictation** with Apple's on-device Speech recognizer (`ar-EG` preferred,
  falling back to `ar-SA`). No model downloads — Apple Speech is the only engine.
  English words spoken mid-sentence stay in English.
- **Light-touch post-processing**: end punctuation on by default. Spoken commands,
  filler removal, repeat collapsing and digit conversion are off unless you turn
  them on in the app (Settings → Dictation Cleanup).
- **Gboard-order Arabic layout** (row 1 `ض ص ث ق ف غ ع ه خ ح ج`, row 2
  `ط ك م ن ت ا ل ب ي س ش`, row 3 `د ظ ز و ة ى ر ؤ ء ذ` + delete; `ئ` on long-press
  `ي`, `لا` on long-press `ل`) plus an English layout. Swipe the spacebar to switch
  language — there is no globe key.
- **Suggestion bar + conservative autocorrect** for typing (never applied to
  dictation), with a personal learned-words dictionary: words you use repeatedly —
  names especially — are learned and suggested; undoing a correction teaches it
  instantly. Both can be toggled in the app under Settings → Keyboard.
- **Clipboard history** with pinning (captured when you open the clipboard
  panel — auto-capture on keyboard open is an opt-in setting, off by default,
  because reading the pasteboard unprompted makes iOS ask "Allow Paste"
  again and again).
- **Snippets** (type the trigger and a space to expand it, `{date}`/`{time}`
  variables included), **Scan Text** (OCR into the current field), a
  **recent-emoji strip** that learns your order, a **number row** (hold a
  digit for its Arabic-Indic form ١٢٣), and a **keyboard size control**
  (0.85 / 1.0 / 1.15 / 1.3).
- **Next-word prediction** from your own typed word pairs, **contact names
  and iOS text-replacement shortcuts** in the suggestion bar, English
  **auto-capitalization** with one-shot shift and double-tap caps lock, and
  **swipe-left on delete** to delete the previous word.
- **Tools panel** (grid button): Emoji, Clipboard, Snippets, Scan Text, Settings,
  Size. Staged hold-delete: characters, then faster characters, then whole words.
- Dark rounded keys, wide spacebar labelled العربية, big blue circular return key.
  No GIF, anywhere.

## How dictation works

An iOS keyboard extension cannot use the microphone, so the BolaBoard app records
and transcribes while the keyboard asks it to. The app and the keyboard talk
through an **App Group** shared container. If an install loses that shared channel
(a signer that didn't entitle the group), both the app and the keyboard say so
plainly — "Shared Channel Missing" — instead of blaming the microphone. Reinstall
with **Keep App Extensions** to fix it.

## Install (sideloading)

1. Get the latest IPA from this repo's GitHub Releases (`sayboard-ipa-*` tags).
2. Install with **AltStore** or **SideStore**. When asked, choose
   **Keep App Extensions (Use Main Profile)** — this keeps the keyboard extension
   and the App Group that the microphone handoff depends on.
3. Open the BolaBoard app once after installing, then enable the keyboard in
   iOS Settings → General → Keyboard → Keyboards, with **Allow Full Access** on.
4. Free Apple ID installs expire after 7 days: refresh before then (SideStore:
   connect LocalDevVPN → Refresh All; Wi-Fi required).

## Troubleshooting

In the app: **Settings → Report a Problem → Copy Diagnostics**, then paste the
text anywhere to read it. The `appGroup` line is the important one:

- `container=<a path>` — the shared channel works.
- `container=nil` — the install is missing its App Group; reinstall with
  Keep App Extensions.
- `profileGroups=…` shows the groups your signer actually entitled (read from the
  embedded provisioning profile), and `altGroups=…` the ones AltStore listed.

## Building

The Xcode project is generated — never edit `.xcodeproj` by hand.

- `project.yml` is the source of truth (XcodeGen). App/keyboard bundle IDs:
  `app.sayboard` / `app.sayboard.keyboard`; App Group `group.app.sayboard.shared`;
  deep-link scheme `sayboard`.
- CI is two manually-dispatched GitHub workflows:
  - `.github/workflows/test.yml` — runs the full unit-test suite.
  - `.github/workflows/build-ipa.yml` — builds the unsigned IPA and uploads it as
    an artifact; releases are cut from that artifact with the IPA attached.

Version numbers live in `Sayboard/Info.plist` and `SayboardKeyboard/Info.plist`
(`CFBundleShortVersionString` / `CFBundleVersion`) — bump both together.

## Layout of the repo

- `Sayboard/` — the host app (recording, transcription, settings, history).
- `SayboardKeyboard/` — the keyboard extension.
- `Shared/` — code shared by both (settings, App Group resolution, cleanup,
  suggestion engine, learned words, bundled Arabic wordlist).
- `SayboardTests/` — unit tests (Swift Testing).
