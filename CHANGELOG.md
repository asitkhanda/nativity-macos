# Changelog

All notable changes to Nativity for Mac. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the
versions follow `MARKETING_VERSION` in `project.yml`.

Write each change under **Unreleased** as you make it. `scripts/bump-version.sh` turns that section into the new version's entry
(with today's date) and opens a fresh, empty **Unreleased** for the next one.

## [Unreleased]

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

[Unreleased]: https://github.com/asitkhanda/nativity-macos/compare/v1.6.0...HEAD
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
