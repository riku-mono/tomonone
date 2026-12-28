# Contributing to Tomonone

Issues and pull requests are welcome in English or Japanese.
（日本語での Issue・PR も歓迎します。）

Contributions are licensed under the [MIT License](LICENSE), like the rest of the code.

## Before you start

- **Bugs and ideas**: open an issue with a template. Hide serial numbers and personal device names.
- **Security issues**: follow [SECURITY.md](SECURITY.md) instead.
- For larger changes, open an issue first.

## Workflow

1. Branch from `main` (`feat/…`, `fix/…`, `docs/…`, `chore/…`).
2. Write commit messages in English, in the imperative mood ("Add …", "Fix …").
3. Open a pull request with the template: what changed, what you verified, and what still needs checking.

## Build and test

Requires macOS 27 and Xcode 27.

```bash
scripts/test.sh      # build and unit tests
scripts/strings.py   # after a build: missing, unused or untranslated strings
```

To check real devices, connect a second output and run the Debug app with `--check`. It takes about 10 seconds and plays the added device at 2%. Quit Tomonone first.

```bash
open -n --stdout /tmp/tomonone.log build/DerivedData.noindex/Build/Products/Debug/Tomonone.app --args --check
```

## Rules of the codebase

- **Protect people's ears.** Ramp up when a route starts or changes. When a level is unknown, be silent rather than loud.
- **Always give playback back.** On failure, return to normal playback. Never change the macOS default output or devices the user made in Audio MIDI Setup. After changing the audio path, check that nothing is left behind after `kill -9`.
- **The audio callback** (`Tomonone/Audio/Realtime.c`) must not allocate, lock, log or call Swift.
- `Tomonone/Core` does not depend on Core Audio and is covered by Swift Testing.
- UI follows [DESIGN.md](DESIGN.md) (Japanese). Sizes and timings live in `DesignTokens.swift`. Add a preview for every new state.
- Strings: English source, Japanese in `Localizable.xcstrings`, both complete.
