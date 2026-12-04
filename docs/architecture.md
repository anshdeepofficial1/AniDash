# Repository architecture

AniDash is a multi-platform Flutter application with a separately deployed marketing site and serverless APIs.

| Path | Responsibility |
| --- | --- |
| `lib/core/` | Networking, services, source registry, repositories, models, tasks and theme |
| `lib/data/`, `lib/hive/` | Local persistence and data models |
| `lib/features/` | Feature screens and state: home, browse, watch, downloads, manga, extensions, AI, news, settings, library and more |
| `lib/shared/` | Shared authentication, providers, localization and UI |
| `lib/router/` | Application navigation, including desktop routing |
| `android/`, `ios/`, `linux/`, `macos/`, `windows/` | Native Flutter runners and platform resources |
| `packages/` | Local dependencies, including the player and extension bridge; required by `pubspec.yaml` |
| `assets/` | Application resources and README badges |
| `api/` | Root Vercel serverless functions |
| `website/` | Static marketing website and alternate deployment layout |
| `test/` | Automated application tests |
| `scripts/`, `tools/` | Packaging, development and asset maintenance utilities |
| `.github/` | CI, release automation, security and README badge generation |
| `screenshots/` | Documentation images; website has separate deployed copies |
| `docs/` | Developer guides and architecture notes |

## Build entry points

Use the Flutter version pinned in `.fvmrc`, resolve dependencies with `flutter pub get`, then run `flutter analyze`, `flutter test`, and `flutter build apk --debug` with a configured Android toolchain. Release workflows also consume `release_notes.md`, installer scripts, platform settings and release credentials. Keep the root `pubspec.yaml`, `pubspec.lock`, `vercel.json` and platform paths in place.
