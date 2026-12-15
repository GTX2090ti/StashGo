# StashGo

**An iOS client for your Stash media library.** A Flutter app that brings browsing, bulk editing, scraping, identification, de-duplication and job monitoring out of the browser and onto the phone.

Built for **Stash 0.31.x**, requires **iOS 15+**, built with **Flutter 3.50.2 / Dart 3.14**.

[中文说明](README.md) · [Changelog](CHANGELOG.md) · [iOS build guide](BUILD_IOS_EN.md) · [Downloads](https://github.com/GTX2090ti/StashGo/releases)

---

## Why this exists

Stash's built-in web UI on a phone is workable at best: a single-column list, no entry point for bulk work, de-duplication done by hand, scraping one scene at a time. StashGo turns those frequent chores into interactions that feel native:

| Task | In StashGo |
|---|---|
| Browsing | Two-up landscape cards with infinite scroll that keeps your position |
| Finding | Four-way parallel merged search (title / path / details + performers + tags + studios), results cached for 60s |
| Bulk editing | Multi-select then favourites, ratings, tags, merge, cover generation, studio, performers |
| Metadata | Three scrape modes plus Stash-box, multi-source batch identify |
| Duplicates | phash distance + duration diff, merge in bulk |
| Privacy | Auto-blurred thumbnails, Face ID / Touch ID lock, API key in the Keychain |

## Features

### Scenes

- Two-up landscape cards: cover, duration, resolution, favourite star, subtitle badge
- Infinite scroll, scroll position preserved on return, no pager buttons
- Sorting: added / modified / title / file size / duration / rating / studio (0.31.1 enums)
- Filters: rating / date / duration / favourite / studio / performer / tag (multi-select with search)
- Multi-select batch: favourite, rating, tags, merge, generate cover, set studio, add performers, select all
- Detail page: cover (manual override wins, shown uncropped), metadata, performer / studio / tag navigation, edit, scrape, generate cover, favourite, clear all scrapes, copy file path
- Age at filming on performer chips ("name · N years"), derived from birth / death date when the scene has no date
- File section: full path on its own line, plus size / duration / modified time; multiple files shown per block, one can be made default

### Performers / studios / tags

- Card lists with infinite scroll, search and sorting; portrait cards for performers and studios (3 columns on phones)
- Performer detail grouped into basics / body / career / images / social / archive, collapsed headers show how many fields are filled; age derived from birth (or death) date
- Edit and create share one grouped form that submits only changed fields (a cleared field is really cleared server-side)
- **Performer merge**: merge duplicate records from the detail page with multi-select source search
- Studio detail shows parent / child studios; add from the list, delete from the detail page with confirmation
- Tags: browse all tags and their scenes; related scenes on the detail page

### Scraping

- Three modes: fragment / name / URL scraping
- Sources: local scrapers plus Stash-box (StashDB and friends); fragment mode searches the box with local performer names
- Preview: title / aliases / birthdate / country / measurements / career span / tags with images, "apply and write back" pinned on top
- Performer scrapes keep the current name by default; write-back is 0.31.1-aware (`height_cm` / `alias_list` / `performer_input`)
- Tags and existing studios are never clobbered: scraped tags are unioned with local ones (the server treats `tag_ids` as a full replacement, so the merge is client-side)
- Name-clash protection: when a same-named performer already exists, the name is skipped and the other fields still save
- Clear all scrapes on the scene detail page wipes details / date / URLs / studio / performers / tags and restores the title from the file name, leaving rating, play count and cover untouched (double confirmation)
- Scrape errors localised (404 / timeout / not implemented / site fetch failures)

### Scanning / jobs / generation / identify / duplicates

- Scan everything or pick second-level folders, with optional covers / video previews / preview thumbnails / phashes
- Job queue with live progress for scans, generation and cleanups
- Cover generation: single scene, multi-select batch, or library-wide from the jobs page (0.31.1 `metadataGenerate` + `sceneIDs`)
- Every generate option exposed: markers, marker screenshots, transcodes, image phashes, image thumbnails, clip previews
- **Batch identify**: multiple scrape sources matched by priority
- **De-duplication**: find near-duplicates by phash distance plus duration diff, merge in bulk

### Stats / plugins

- Stats page with library-wide totals for scenes, images, performers, studios and tags
- Plugins page: installed plugins, enabled state, task and hook counts
- Scraper packages page: installed packages, search an index and install several at once, dependencies pulled in automatically, install progress tracked, scrapers reloaded when done

### Servers and settings

- Multiple server profiles (LAN / WAN URL plus API key, path prefixes supported), one-tap switching in the toolbar, automatic pick by latency
- Connection test, network log, diagnostics page (profile / route / latency / Stash version)
- Favourites page with three tabs: scenes (organised) / performers (starred) / studios (starred)
- Safe mode: thumbnails auto-blurred, long-press to peek
- Biometric lock: Face ID first, fingerprint fallback (`local_auth`)
- Theme: system / light / dark
- Three UI languages (简体中文 / English / 日本語), follow the system or force one

## Install

The IPA on the Releases page is **unsigned** and cannot be installed as-is:

1. Re-sign it with your own certificate and provisioning profile (Xcode, `codesign`, or Sideloadly's automatic signing)
2. Sideload with AltStore / Sideloadly, or run `flutter install` from a dev setup
3. A free Apple ID signature expires after 7 days; re-sign when it does

## Build

The Flutter version is pinned in `.flutter-version` (currently `3.50.2`); `pubspec.yaml` declares `sdk: ^3.14.0` and `flutter: ">=3.50.2"`.

```bash
flutter pub get
flutter build ios --release --no-codesign
```

Flutter unsigned IPAs come from GitHub Actions; Codemagic now only builds and tests the native iOS app on a simulator:

- **GitHub Actions**: `.github/workflows/ios-ipa.yml`, installs the SDK named in `.flutter-version`, runs on push to `main` or manual dispatch, produces an unsigned IPA
- **Codemagic**: `codemagic.yaml` has a single `ios-native-simulator` workflow — installs XcodeGen, builds `ios-native/` for the simulator and runs `xcodebuild test`; no signing, no IPA (see [ios-native/README.md](ios-native/README.md))

Local builds, on-device signing and re-signing steps are in [BUILD_IOS_EN.md](BUILD_IOS_EN.md).

## Repository layout

| Path | Contents |
|---|---|
| `lib/` | All Dart code (pages, GraphQL client, job queue, local storage) |
| `ios/` | iOS project (Runner, Info.plist, AppDelegate) |
| `.flutter-version` | Pinned Flutter SDK version, shared by local builds and CI |
| `codemagic.yaml` / `.github/workflows/` | iOS cloud pipelines (Codemagic: native simulator build & test; GitHub Actions: Flutter IPA) |
| `BUILD_IOS_*.md` | Local build and IPA packaging details |
| `ios-native/` | Native iOS implementation (SwiftUI / iOS 26) — architecture and migration map, see [ios-native/README.md](ios-native/README.md) |
| `CHANGELOG.md` | Per-version change log |

## Versioning and platforms

- App version lives in `pubspec.yaml` as `version: X.Y.Z+build` (`CFBundleShortVersionString` / `CFBundleVersion`); the about page shows the `APP_VERSION` injected at build time.
- The Flutter SDK version is separate and lives only in `.flutter-version`.
- Platform history: from v1.6.90 iOS and HarmonyOS shared this repository and one `lib/`; **since v1.7.2 the project is iOS-only** — the `ohos/` project, the HAP workflow and the `local_auth_ohos` / `shared_preferences_ohos` dependencies are gone, and historical HAPs remain in older releases.
- Per-version notes: [CHANGELOG.md](CHANGELOG.md).

## Known limits

- iOS only, and no video playback: watching still happens in Stash's web UI or an external player.
- Not on the App Store; only unsigned IPAs are published.
- No `material_ui` / `cupertino_ui` migration yet: Flutter 3.50 only deprecates the bundled Material libraries, `flutter/material` still compiles.
