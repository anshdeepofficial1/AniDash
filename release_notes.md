# AniDash v4.1.0 — Playback Reliability, Source Memory, and Device Sync

## What changed

### Playback, downloads, and sources
- Fixed downloaded playback inheriting online quality/source state, which could silence Japanese audio after selecting Auto or 1080p.
- Downloaded files now keep a dedicated offline playback state; network quality and audio switches are hidden while playing local media.
- Each anime remembers its own selected source and language without changing the source used by other titles.
- Source requests and caches are isolated by provider so a late response cannot replace the user's active source.
- Retained the verified source fallback and provider-health behavior without changing the working video engine.

### UI and discovery fixes
- Fixed the manga source picker opening underneath the floating navigation bar.
- Refined episode source selection, matching, and current-episode positioning.
- Added a one-time 4.1.0 introduction for **@anidash.official** and AniDash Go.
- Kept Instagram in About with its proper brand mark and external profile preview.

### Continue Watching and AniDash Go
- Exact remote playback timestamps now replace stale local timestamps instead of waiting for the episode to be opened on the phone.
- Progress synchronization and source routing preserve the active anime, episode, language, and provider context.
- Retains compact AniDash Go device cards, secure pairing metadata, and device-session management.

## Verification
- Flutter analysis and the complete regression suite run before release.
- Live source diagnostics validate catalogue, episode, server, and final media resolution.
- All four signed Android APK variants are built by the protected release workflow.

## Android downloads
- **Universal** — safest choice when the device architecture is unknown.
- **arm64-v8a** — most modern Android phones and tablets.
- **armeabi-v7a** — older 32-bit ARM devices.
- **x86_64** — Android emulators and x86_64 devices.

AniDash's in-app updater continues offering the same APK architecture already installed on the device.

---
**Full changelog**: https://github.com/anshdeepofficial1/AniDash/compare/v4.0.0...v4.1.0
