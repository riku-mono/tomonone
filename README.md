<p align="center"><img src="docs/design/icon.png" width="128" alt=""></p>

<h1 align="center">Tomonone</h1>

<p align="center">Play your Mac's sound on several devices at once, each at its own volume.</p>

<p align="center"><strong>English</strong> · <a href="README.ja.md">日本語</a></p>

> [!NOTE]
> Early development. Playing on two wired devices works; Bluetooth, displays and long sessions are not verified yet.

<p align="center"><img src="docs/design/1-panel.png" width="600" alt="UI mock-up: a menu bar panel with an overall volume bar and three devices"></p>

*UI mock-up with fake data.*

## What it does

- Play to two or more outputs at the same time: built-in, USB, HDMI / DisplayPort and Bluetooth
- Save combinations as presets, and control them from Shortcuts
- Keep the balance between devices while the usual volume keys change the overall volume
- Line up devices that sound late, such as Bluetooth speakers
- Leave nothing behind: your Mac's sound settings stay as they were

It needs the System Audio Recording permission. Audio is never saved or sent anywhere, and microphones are never opened ([details](SECURITY.md)).

## Known limits

- When the Mac's output has no volume of its own, as with many HDMI displays, the volume keys do nothing. Use the slider in Tomonone.
- Headsets that are one device for both sound and microphone may be refused.
- There is no download yet; build it from source.

## Build and run

Requires macOS 27 and Xcode 27. Open `Tomonone.xcodeproj` and press ⌘R, or run the tests with `scripts/test.sh`.
Builds are ad-hoc signed unless you add a `Local.xcconfig` (see [Signing.xcconfig](Signing.xcconfig)).

## Experiments

These need a code-signing identity (`SIGN_IDENTITY`, "Apple Development" by default).

```bash
spikes/d0/build.sh && open build/d0.noindex/D0Prototype.app   # UI prototype, no sound
spikes/m0/build.sh && open build/m0.noindex/M0Probe.app       # audio probe, plays real sound
```

Design documents are in Japanese: [SPEC.md](SPEC.md), [DESIGN.md](DESIGN.md), [M0 results](docs/m0-results.md).

## Contributing and license

See [CONTRIBUTING.md](CONTRIBUTING.md). Report security issues as described in [SECURITY.md](SECURITY.md).
[MIT License](LICENSE).
