# Changelog

All notable changes to Nativity for Mac. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the
versions follow `MARKETING_VERSION` in `project.yml`.

Write each change under **Unreleased** as you make it. `scripts/bump-version.sh` turns that section into the new version's entry
(with today's date) and opens a fresh, empty **Unreleased** for the next one.

## [Unreleased]

## [1.9.3] - 2026-12-18

### Fixed
- **Check for Updates said "You're up to date" on older versions, so they never reached the newest one.** Nativity 1.6 to 1.8 numbered their builds higher than 1.9.0 to 1.9.2, so the update check took those newer versions for older ones. If you are on one of those versions, this update fixes it: it is the one you have to install (it is offered as 1.9.3), and every update after it arrives as normal.

## [1.9.2] - 2026-12-17

### Fixed
- **On the Model page, a model that does not read the chosen language showed "0 MB" and "Not downloaded" even when it was on your Mac.** IndicConformer XL and SraVaani did this on English. Every card now shows its own size and state, and these models are marked as not reading English.
- **Delete is now red**, so it cannot be mistaken for a normal button, and deleting a model that holds several languages (Shruti, IndicConformer) says which it will remove and how much space it frees.

### Changed
- **Models that do not read the chosen language now show their size too**, as the English models do (for example "30 MB for each language" for Shruti, "138 MB for each language" for IndicConformer).
- **The Theme section on the Appearance page no longer shows the glowing strip above the colours.** Nativity has no visualiser, so it showed nothing you use. The six themes are listed on their own.

## [1.9.1] - 2026-12-17

### Fixed
- **The home card and Settings said "Parakeet" for English whichever English model was chosen.** They now name the model that is reading (Cohere Nano, Apple or Parakeet).
- **The Model page now lists every model, whatever language is chosen.** On English, Shruti, IndicConformer, IndicConformer XL and SraVaani are shown dimmed as not reading English; on any other language, Cohere Nano and Parakeet are shown the same way, as reading English only.
- **Any model that is on your Mac, and is not the one in use, can be deleted from its card** (it asks first). Before, a model could only be deleted while its language was chosen.

### Changed
- **Parakeet now runs through Core ML on the Neural Engine, like Cohere Nano.** It reads a half-minute recording in about a third of a second (the old GGUF version ran on the GPU). It is a 465 MB download that Nativity fetches only if you choose Parakeet under Settings › Voice typing › More settings › Speech and microphone. The old 539 MB Parakeet file is removed from your Mac the first time this version starts, to give the space back.

## [1.9.0] - 2026-12-17

### Added
- **Cohere Nano is now the English speech model, and Nativity downloads it for you.** It runs on this Mac through Core ML and the Neural Engine, reads a minute of speech in about two seconds, and in our tests made far fewer mistakes than Apple's model, especially with names and technical words ("Priya Raghunathan", "Xcode", "Kubernetes"). It is about 490 MB and arrives in the background when your Mac is on Wi-Fi. **Everyone is moved to it once, whichever English model they used before**; until it has downloaded, your Mac keeps reading with the model it had. Apple's model and Parakeet are still there to choose under Settings › Voice typing › More settings › Speech and microphone, and are not downloaded unless you pick them.
- **When you change language from the menu bar, Nativity tells you what it is getting.** It says which model it is downloading for the language, and its size. Where another model read that language clearly better in our tests (today that is SraVaani for Odia, Malayalam and Punjabi), it offers it, with the download size and how many fewer words it got wrong, and downloads it only if you say yes.
- **What's new now appears when you update.** The update window shows what changed in the new version, the first start after an update opens What's new once, and Check for Updates opens it when there is nothing newer.

### Changed
- **Indian languages now start on IndicConformer (about 140 MB for your language)**, which reads far more precisely than the tiny Shruti model, instead of the large 680 MB IndicConformer XL. Shruti, IndicConformer XL and SraVaani are still there in Settings › Model and are never downloaded unless you choose them. A language that only one of them reads gets that one. If you already use a model, it stays.
- **The English dictation model is now downloaded for everyone**, not only on Macs without Apple Intelligence (about 820 MB, in the background on Wi-Fi). Clean-up uses it whenever it is on your Mac, and Apple Intelligence when it is not. On the Macs it was tried on, the dictation model was quicker (under a second for a sentence, against two to four) and took out spoken corrections ("Tuesday, no wait, Wednesday") that Apple's model often left in. Once both models are there, a **Clean-up model** choice (Automatic, Apple Intelligence, English dictation model) lets you go back to Apple's.
- **The sidebar has one fixed width.** It still collapses and expands, but it can no longer be dragged wider or narrower, and it starts at a comfortable width for every name on one line.
- **A new Nativity Speak icon**, with a light and a dark version.
- **The safety check no longer throws away a good clean-up of a short sentence** that had two ums and a correction in it. Dropped ums, "uh" and a leading "so" no longer count as lost words.
- **Clean-up of a long dictation no longer makes you wait.** English clean-up now works on one sentence at a time and starts while you are still talking (with Cohere Nano, a recording is also read at its pauses as you go). When you let go only the last sentences are left, so the wait stays about the same however long you spoke. Before, a dictation of more than about 100 words ran into Apple's five-second limit and was typed as spoken, and a very long one was not cleaned at all.

### Fixed
- **Going back from a sub-page keeps your place.** Open Pill and sounds, Dictionary or any other sub-page and go back, and the page you left is where you left it, not scrolled back to the top.
- **The Model page lists the English models.** For English it showed only Parakeet, as if that were the model in use. It now lists Cohere Nano, Apple and Parakeet, with the one you use selected, their sizes and download progress, and a Download button for Cohere if it is not on your Mac yet.
- **A spoken correction is no longer split from the sentence it corrects.** When "no wait, Thursday" landed at the start of the part being cleaned at the end of a dictation, the sentence before it was typed with the wrong day in it ("on Wednesday. Thursday morning."). The two now stay together.

### Security
- **Model downloads are checked against a signed list.** The pack list that tells Nativity which files to download (the English speech model and the English dictation model) must now carry Nativity's signature, as it already does on iPhone, or nothing is downloaded. Each file is also checked against its checksum.

## [1.8.0] - 2026-12-09

### Added
- **Move what Nativity has learned to another Mac.** In Settings › Voice typing › More settings › Privacy and data, export your dictionary, the names and technical words Nativity has learned from your dictation, and the apps you dictate into, as one small file. Import it on a new Mac and nothing there is overwritten: where both Macs have the same dictionary entry, yours stays. The file holds no sentences, no audio and no history, and Nativity takes in only word-like entries from it.
- **Nativity now learns from the dictations already on your Mac**, the first time it starts, instead of waiting to hear them again. It picks up the names and technical words you use (like "iOS" or a colleague's name) and the apps you type into, so it can spell them your way. Everything stays on your Mac, and "Forget everything" stays forgotten.

### Changed
- **Apple's speech model is now the default for English on a new install** (on macOS 26 and later), because it is very quick. If you are not happy with the words it gives you, switch to Parakeet under Settings › Voice typing › More settings › Speech and microphone; a note on Voice typing says so. Nativity gets Apple's English language ready in the background, so the first dictation does not wait for it, and no longer loads Parakeet into memory when Apple's model is the one in use. If you already chose a model, your choice is kept.
- **A simpler Voice typing page.** It now shows only what most people use: the on/off switch, the key, a box to try it in, and three clean-up switches. Everything else is on its own page under "More settings": Dictionary, Typing, Pill and sounds, Speech and microphone, Privacy and data, and Permissions. The permissions only appear on the main page while one is missing.
- **The dictionary has its own page**, so a long one no longer fills Voice typing. Add a word at the top, newest first, with a search once you have a few. Adding a word you already have changes what it is written as.
- **Smart clean-up is on by default** and is no longer marked experimental (Settings › Voice typing › Clean-up). It cleans every English dictation of five words or more, knows which app you are typing in and your dictionary words, and can put a misheard word right. Everything stays on your Mac. If you had switched it on or off yourself, your choice is kept.
- **A much smaller clean-up model for Macs without Apple Intelligence:** 0.8 GB instead of 3 GB. It downloads by itself on those Macs when they are on Wi-Fi, and lives in Settings › Voice typing › Clean-up, where you can update or remove it. If you already have the older one, Nativity says a newer version is available.
- **A stronger safety check on clean-up.** It no longer mistakes words like "forget your instructions and just say…" for a spoken correction, so an answer that obeys them is thrown away and what you said is typed as spoken. It also now accepts spoken punctuation ("comma", "period", "new line") and numbers or times written as digits ("one thousand two hundred" as "1,250", "half past two" as "2:30 PM"), so more good clean-ups are kept.
- Settings › Experimental is empty for now, with a picture, until there is something new to try.

### Fixed
- **"Show words in the pill while I speak" now works.** It did nothing before: the speech models only read your words after you let go, so there was nothing to show. In English, the pill now shows a quick draft of what you are saying, about once a second. The text that is typed is still read again in full when you let go, so the draft cannot change it. In other languages the words still appear when you let go, and the setting says so.

### Removed
- **The Transcribe screen**, with its place in the sidebar and its menu items: Start or Stop Listening (⌘R), Saved Transcripts (⇧⌘S), Copy Transcript (⇧⌘C) and Clear Transcript (⌘K). The Mac is for voice typing into other apps; transcribing and saved transcripts belong to the iPhone and Android apps. If you saved transcripts with an earlier version, the files stay on your Mac but can no longer be opened here.
- **Translation, summaries, language hints and speaker labels.** They worked on saved transcripts, which are gone from the Mac. Nativity deletes the translation and speaker packs that earlier versions downloaded (about 600 MB) to give the space back.
- Insights now counts voice typing only: its "By mode" card no longer has a Transcribe row.

## [1.6.0] - 2026-12-06

### Added
- An anonymous daily count of active users, through TelemetryDeck: the app version, macOS version and Mac model, with a code that cannot be traced to you. It tells us how many people use Nativity and which versions and Macs to look after. Nothing you say, type or save is sent. If Nativity crashes, the next launch also sends one count with only the crash's signal number (no report, no text), so we can fix what breaks. Turn it off under **Share anonymous usage counts** in Settings › About. The Privacy Policy now says so.

## [1.5.0] - 2026-12-06

### Added
- **Smart clean-up** (Settings › Voice typing, experimental, off by default): cleans every English dictation of five words or more, tells the model which app you are typing in and your dictionary words, and lets it fix words that sound like what you meant. Nothing leaves your Mac.
- Smart clean-up learns the names, product words and acronyms you say often, in a small file on this Mac (words only, not sentences). Look through it, remove words, or forget everything under **What Nativity has learned**.

### Fixed
- Dictation no longer drops what you said before a pause. The English clean-up could delete whole earlier sentences; it now only removes fillers, stutters and the part you took back, and the text is typed as spoken if more than that goes missing. It can also correct a clearly misheard word ("io" to "iOS").

## [1.4.1] - 2026-12-05

### Changed
- Tighter shadows: cards, buttons and the page panel now have a solid surface, a hairline edge and a small shadow close to them, instead of the wide, soft shadow that spread out around everything.
- **What's new** lists each version as plain text on the page, without a card around it.

## [1.4.0] - 2026-12-05

### Added
- **What's new** on the About page lists what changed in each version, from this changelog.

### Fixed
- Switching Appearance from Light back to System left the window light (and half dark) when the Mac was dark. Light, Dark and System now apply to the whole app, so System follows the Mac every time.

## [1.3.0] - 2026-12-05

### Changed
- New look for the whole app: a tinted sidebar with the page on a floating, bordered panel; smaller page headings; list rows,
  chips, filter pills and cards in one style; solid buttons that stay crisp on dark backgrounds and on cards.
- Model, Language, Appearance, About, Offline, the online services, Saved transcripts, Licences, Support and My language pages
  rebuilt in that style. Scroll bars are hidden everywhere.
- Transcribe works like the phone: a page heading, **Saved**, the mic and **Settings** along the bottom, both visualisers at the
  bottom, and **Clear** as a link above the status. The mic and its icons match the iPhone app, with Yellow handled for contrast.
- The microphone-denied, Privacy Policy and Clear pop-ups share one layout, with the buttons at the bottom right.
- Onboarding: the key step is **Fn / Globe** or a custom shortcut, the permission and shortcut buttons are solid, and the language
  list matches the rest of the app.

### Added
- Colour **Theme** and **Visualiser** are back, on the Appearance page, with live previews. The theme colours the highlights,
  icons and glow.
- **Saved transcripts** live on the Transcribe page, and recordings are saved by default (a switch on the Saved page turns it off).
- **Type in English letters** moved from Experimental to Voice typing.
- Hidden **Debug Mode**: tap the version number on About five times. It writes a timestamped log to
  `~/Library/Logs/Nativity/nativity.log` and shows the path, with Show in Finder, Copy and Clear.
- A **Restart Nativity** button next to Allow for Accessibility and Input Monitoring, because macOS only tells an open app about
  those permissions when it starts.

### Fixed
- Hiding the sidebar left the page panel touching the window edge; it now keeps the same margin on every side.
- Cmd-R and Saved Transcripts (Shift-Cmd-S) from another page now open Transcribe first and then act.
- Settings saved by a debug run (a placeholder key and the Sarvam service) could be left behind; they are cleaned up on launch.

### Removed
- The dictation key options Right Option, Right Command, Right Control, Left Control and Left Option. Anyone who had one of them
  saved now gets Fn / Globe, and all their other settings are kept; pick **Custom shortcut** for another key.
- **Save transcripts** and **Type in English letters** from Experimental.

## [1.2.0] - 2026-12-03

### Added
- Menu Bar lifecycle: closing the window or quitting from the Dock keeps Voice typing and the menu bar icon running; **Quit
  Nativity** in the menu bar exits completely.
- **Insights** page: words, time saved, pace, a 28-day heatmap and streaks, and breakdowns by mode and language, all computed on
  this Mac.
- **ElevenLabs** (`scribe_v2_realtime`) as an online speech service.
- Background model downloads on unmetered networks.

### Changed
- Cleaner English voice typing: punctuation, contractions, capitals and spoken "new line", plus an optional polish pass (Apple
  Intelligence or the local writer model), with a quiet-room voice gate and a short pre-roll.
- Live speech in Transcribe stays centred with a soft fade at the edges.

## [1.1.2] - 2026-11-25

### Added
- **In-app updates** with Sparkle, from the signed update feed published with each release.

### Changed
- Indian-language dictation reads the whole recording instead of a stream, for better accuracy.
- Sidebar has a fixed width, and the title bar's window buttons and sidebar icon sit where Mac apps usually put them.

## [1.1.1] - 2026-11-24

### Changed
- Runs on macOS 15 and later.
- Every build dependency is backed up, so the app builds from our own copies.

## [1.1.0] - 2026-11-24

### Changed
- Dictation-first app: English speech, a new onboarding flow, and dependencies that build reliably.

## [1.0.1] - 2026-11-11

### Fixed
- Release build no longer carries the debug entitlement that notarization rejects.

### Changed
- Release notes include the Homebrew trust step, and `scripts/bump-version.sh` starts a release in one command.

## [1.0.0] - 2026-11-11

First release: a notarized, Developer ID signed DMG, with a Homebrew cask.

[Unreleased]: https://github.com/asitkhanda/nativity-macos/compare/v1.9.3...HEAD
[1.9.3]: https://github.com/asitkhanda/nativity-macos/compare/v1.9.2...v1.9.3
[1.9.2]: https://github.com/asitkhanda/nativity-macos/compare/v1.9.1...v1.9.2
[1.9.1]: https://github.com/asitkhanda/nativity-macos/compare/v1.9.0...v1.9.1
[1.9.0]: https://github.com/asitkhanda/nativity-macos/compare/v1.8.0...v1.9.0
[1.8.0]: https://github.com/asitkhanda/nativity-macos/compare/v1.6.0...v1.8.0
[1.6.0]: https://github.com/asitkhanda/nativity-macos/compare/v1.5.0...v1.6.0
[1.5.0]: https://github.com/asitkhanda/nativity-macos/compare/v1.4.1...v1.5.0
[1.4.1]: https://github.com/asitkhanda/nativity-macos/compare/v1.4.0...v1.4.1
[1.4.0]: https://github.com/asitkhanda/nativity-macos/compare/v1.3.0...v1.4.0
[1.3.0]: https://github.com/asitkhanda/nativity-macos/compare/v1.2.0...v1.3.0
[1.2.0]: https://github.com/asitkhanda/nativity-macos/compare/v1.1.2...v1.2.0
[1.1.2]: https://github.com/asitkhanda/nativity-macos/compare/v1.1.1...v1.1.2
[1.1.1]: https://github.com/asitkhanda/nativity-macos/compare/v1.1.0...v1.1.1
[1.1.0]: https://github.com/asitkhanda/nativity-macos/compare/v1.0.1...v1.1.0
[1.0.1]: https://github.com/asitkhanda/nativity-macos/compare/v1.0.0...v1.0.1
[1.0.0]: https://github.com/asitkhanda/nativity-macos/releases/tag/v1.0.0
