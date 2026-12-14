# Contributing to Nativity for Mac

Issues and pull requests are welcome.

## Set up

You need macOS 15 or later on Apple Silicon, Xcode 26 and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
xcodegen generate
xcodebuild -project Nativity.xcodeproj -scheme Nativity -destination 'platform=macOS' -derivedDataPath build -skipMacroValidation build
```

`project.yml` is the source of truth for the Xcode project. After you add, move or remove a source file, run `xcodegen generate` and commit the updated `Nativity.xcodeproj`.

## Run the tests

```bash
xcodebuild test -project Nativity.xcodeproj -scheme NativityTests -destination 'platform=macOS' -derivedDataPath build-test -skipMacroValidation
python3 scripts/check-debug-isolation.py
```

The tests do not start the app. The `NativityTests` target compiles just the plain-logic files it needs (listed in `project.yml`) so it never touches the microphone, the hotkey, the models or telemetry. If you add logic that can be tested without the app running, keep it free of UI and app-wide state, add its file to that list and write a test next to the others in `Tests/NativityTests`. CI runs both commands on every pull request.

## Running a debug build without setup

Debug builds accept launch flags (`-demo`, `-exp`, `-seed`, `-offline`, `-lang xx`, `-nokey`, `-snap` and more). They exist only inside `#if DEBUG`; `scripts/check-debug-isolation.py` fails if one is read outside it. Debug-only tools live in `Sources/Debug`, see `docs/debug-tools.md`. `-nokey` stops a second copy of the app from answering the dictation key, so use it when another copy is already running.

## Pull requests

- Add a line under **Unreleased** in `CHANGELOG.md` for every user-visible change (Added, Changed, Fixed, Removed). The changelog is shown inside the app, so leave out internal-only changes.
- Keep a change to one concern, and add or update a test when you change dictation clean-up, the safety check (`PolishCheck`), shortcut rules or the key gestures (`HotkeyGesture`).
- Never commit keys, certificates, tokens or `.env` files.
- Anything that sends data off the Mac needs a clear reason, and a line in the Privacy section of the README.

## Reporting a problem

Say what you pressed or said, which app you were typing into, the language and speech model, and your macOS version. **Settings › About** shows the app version. Please do not paste private dictation text.
