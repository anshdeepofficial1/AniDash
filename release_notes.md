# AniDash v4.1.7 — Hindi Source Matching and Login Reliability Update

## What changed in 4.1.7

### Hindi sources
- Added deterministic search fallbacks for punctuation, localized subtitles, and season/part labels used by Hindi extension catalogues.
- Improved Hindi title matching while retaining season guards, so a long AniList title resolves to the correct Hindi season instead of getting stuck on “Needs selection”.
- Added regression coverage for the Re:ZERO Season 4 matching case across installed Hindi providers.

### AniList login
- Restored the Android authorization request to use the redirect URI registered for the AniList client. This fixes mobile login failures caused by overriding it with a second callback URI.
- Kept the existing callback handler and token-preservation behavior intact.

## Verification
- Focused AniList and Hindi-source tests pass.
- Flutter analysis passes for the changed source-routing and authentication files.

---

## What changed

### Languages and accessibility
- Added app-wide language selection with system-language support and right-to-left layouts.
- Added resilient, cached UI translation while keeping anime, manga, episode, and character names intact.
- Improved Arabic and other translated layouts without changing media metadata.

### Playback and sources
- Fixed concurrent HTTP-cache initialization that could make healthy providers appear unavailable when several source requests started together.
- Verified real episode resolution and media delivery through JustAnime, HiAnime, and AniKoto.
- Preserved the selected source per title, including Hindi extension routing and authoritative Hindi title/season matching.
- Kept HLS master playlists when external audio groups are present, preventing silent quality variants.
- Removed the separate Wi-Fi DNS preflight that could reject playable streams.
- Hindi extensions now normalize locale variants such as `hi-IN` and remain discoverable after a cold start.
- Transient Hindi catalog failures no longer become permanent negative matches; source lookup retries the extension catalog safely.

### Reported regressions
- Settings always provides a reliable route back to the main app.
- MyAnimeList login state survives transient API failures.
- Selected seasons, arcs, and current episodes are automatically revealed.
- Incoming-call audio focus keeps resume pending while AniDash is backgrounded.
- AniList login keeps a valid token during a temporary profile response failure instead of falsely reporting an unavailable login.

## Verification
- Flutter analysis: no issues.
- Complete automated suite: 201 passed; 4 opt-in live tests skipped in the normal suite.
- Hindi source and routing suite: 14 passed.
- Live One Piece episode 440 playback probe: JustAnime, HiAnime, and AniKoto passed.
- Deterministic HLS audio, source selection, download audio, audio focus, and reported-issue regressions passed.

## Android downloads
- **Universal** — safest choice when the device architecture is unknown.
- **arm64-v8a** — most modern Android phones and tablets.
- **armeabi-v7a** — older 32-bit ARM devices.
- **x86_64** — Android emulators and x86_64 devices.

AniDash's in-app updater continues offering the same APK architecture already installed on the device.

---
**Full changelog**: https://github.com/anshdeepofficial1/AniDash/compare/v4.1.5...v4.1.6
