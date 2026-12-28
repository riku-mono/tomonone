<h1 align="center">Otowake</h1>

<p align="center">Play your Mac's sound on several devices at once, each at its own volume.</p>

<p align="center"><strong>English</strong> · <a href="README.ja.md">日本語</a></p>

> [!NOTE]
> Early development. There is no app to use yet — only a technical probe and a UI prototype.

<p align="center"><img src="docs/design/1-panel.png" width="600" alt="UI mock-up: a menu bar panel with an overall volume bar and three devices"></p>

*UI mock-up with fake data.*

## What it aims to do

- Play to two or more outputs at the same time: built-in, USB, HDMI / DisplayPort and Bluetooth
- Keep the balance between devices while the usual volume keys change the overall volume
- Line up devices that sound late, such as Bluetooth speakers
- Leave nothing behind: your Mac's sound settings stay as they were

It will need the System Audio Recording permission. Audio is never saved or sent anywhere.

## Try the experiments

Requires macOS 27, Xcode 27 and a code-signing identity (`SIGN_IDENTITY`, "Apple Development" by default).

```bash
spikes/d0/build.sh && open build/d0.noindex/D0Prototype.app   # UI prototype, no sound
spikes/m0/build.sh && open build/m0.noindex/M0Probe.app       # audio probe, plays real sound
```

Design documents are in Japanese: [SPEC.md](SPEC.md), [DESIGN.md](DESIGN.md), [M0 results](docs/m0-results.md).
