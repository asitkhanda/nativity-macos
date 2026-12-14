# Moving to Swift 6 language mode

`SWIFT_VERSION` is `5.0`. This is the measured distance to Swift 6 (checked 2026-12-15 with `SWIFT_STRICT_CONCURRENCY: complete` on the `Nativity` target, still in Swift 5 mode: 115 warnings, all data-race checks that become errors in Swift 6).

| File | Warnings |
|---|---|
| `Core/Offline/EnglishSession.swift` | 21 |
| `Core/Offline/LiteSession.swift` | 14 |
| `Core/Offline/AppleSpeech.swift` | 14 |
| `Core/Offline/OfflineSession.swift` | 12 |
| `Core/Offline/DictationSession.swift` | 11 |
| `Core/Stt.swift` | 7 |
| `Core/NetworkStatus.swift` | 7 |
| `Core/AudioCapture.swift` | 6 |
| `Core/Offline/OfflineModelStore.swift` | 4 |
| everything else | 19 |

The common causes are `self` captured by `@Sendable` closures in the speech session classes (audio and model callbacks run off the main actor) and `var`s captured by concurrently-executing code.

These are not mechanical fixes: they change which thread touches the recording and decoding state, so each needs a run with a real microphone in English, Apple speech and an Indian-language model. Suggested order: the small files first (`NetworkStatus`, `AudioCapture`, `SystemVolume`, `AppUpdater`), then the session classes one at a time, then flip `SWIFT_VERSION` to `6.0`.

To reproduce the count, add `SWIFT_STRICT_CONCURRENCY: complete` under the `Nativity` target's `settings.base` in `project.yml`, run `xcodegen generate`, and build. Do not pass it on the `xcodebuild` command line: it also reaches the package macro targets and fails the build.
