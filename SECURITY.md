# Security Policy

## Reporting a vulnerability

Please **don't open a public issue**. Use GitHub's [private vulnerability reporting](https://github.com/riku-mono/tomonone/security/advisories/new). English or Japanese is fine.

## What the app handles

- **System audio**: while two or more devices play, the app captures the Mac's sound with a Core Audio process tap and plays it on those devices. At most a few seconds stay in memory, for the delay. Audio is never written to disk or sent anywhere.
- **Microphones**: never opened. The app refuses to start if anything other than the tap would come in.
- **Network**: the app makes no connections.
- **Local files**: device names and identifiers, volumes, sync settings and presets are stored in `~/Library/Application Support/Tomonone/settings.json`. Device identifiers can contain serial numbers.
- **Private API**: macOS has no public way to ask whether "System Audio Recording" is allowed, so the app calls two private TCC functions to check and request it. They show the normal macOS prompt and do not bypass it.
- **App Sandbox**: not used.

## Supported versions

Only the latest `main` branch is supported until the first release.
