# AniDash v4.0.0 — News, Social Discovery, and Source Reliability

## What changed

### A broader anime news experience
- Rebuilt the news backend as a failure-isolated aggregator instead of relying on a single publisher.
- Added official and established anime-news feeds, press feeds, video announcements, and regional discovery sources.
- News is deduplicated, relevance-filtered, sorted by publication time, and labeled with its real publisher.
- Added source filters in the app so readers can quickly narrow the feed.
- The app retains a direct Anime News Network fallback if the aggregated endpoint is temporarily unavailable.

### AniDash on Instagram
- Added the official **@anidash.official** profile across Home, News, Settings, and About.
- Added a theme-aware follow card and native sharing for the official profile.
- The News screen now explains that Instagram carries instant anime news and AniDash feature updates.

### Streaming and source verification
- Preserved the authoritative source-selection and fallback behavior introduced in the 3.3 series.
- Added an opt-in live diagnostic that validates catalogue lookup, episode lookup, server resolution, and the final media response.
- JustAnime, HiAnime, and AniKoto were each verified against One Piece episode 440 before this release.
- Provider health remains advisory so a slow probe does not incorrectly disable a source that can still play.

### AniDash Go and project maintenance
- Retains live AniDash Go device management, compact paired-device cards, secure session revocation, and cross-device identity metadata.
- Removed retired browser-streaming endpoints and their obsolete test harnesses.
- Updated the standalone AniDash Media privacy, terms, and data-deletion documentation.

## Verification
- Live built-in-source smoke tests: **3 passed**.
- Flutter regression suite: **177 passed, 3 manual-only tests skipped**.
- Flutter analysis: **no issues**.
- Diff and formatting validation: **passed**.
- All four signed Android APK variants are built by the protected release workflow.

## Android downloads
- **Universal** — safest choice when the device architecture is unknown.
- **arm64-v8a** — most modern Android phones and tablets.
- **armeabi-v7a** — older 32-bit ARM devices.
- **x86_64** — Android emulators and x86_64 devices.

AniDash's in-app updater continues offering the same APK architecture already installed on the device.

---
**Full changelog**: https://github.com/anshdeepofficial1/AniDash/compare/v3.3.10...v4.0.0
