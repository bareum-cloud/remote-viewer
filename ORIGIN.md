# Origin and changes

[한국어](ORIGIN.ko.md)

**Bareum Remote Viewer is a modified version of CokacRemote Viewer (cokactail-viewer).** Bareum Cloud (바름클라우드) modified it between
**23 December 2026** and **29 December 2026** (Korean time, the dates of our first commit and of the commit that adds this page).

This page records facts taken from git, the files and the public GitHub repositories, checked on 29 December 2026. It gives no legal
opinion. What could not be confirmed is listed at the end.

## Where the code comes from

### cokactail-viewer: the base of this app

| | |
|---|---|
| Repository | https://github.com/kstost/cokactail-viewer |
| Commit | [`2adb4be01f42d0b1ad82ef227162d65c2c1d0409`](https://github.com/kstost/cokactail-viewer/commit/2adb4be01f42d0b1ad82ef227162d65c2c1d0409), 23 December 2026 08:42 (Korean time) |
| Version | 1.0.10, tag `v1.0.10` |
| First taken at | [`23a69c80d6dfe8b1bb4be1473b3b087d3f5f6ac6`](https://github.com/kstost/cokactail-viewer/commit/23a69c80d6dfe8b1bb4be1473b3b087d3f5f6ac6), 22 December 2026, version 1.0.9. Our 1.1.0 is based on it. We merged 1.0.10 on 23 December 2026 in commit `8c404da` |
| Copyright | No copyright line and no NOTICE file at that commit. The author of the commits is Seungtae Kim (GitHub: kstost). "Copyright (C) 2026 Seungtae Kim (kstost) and contributors" in our `NOTICE` and About window is our wording |
| License | GNU AGPL 3.0, from its `LICENSE` and README |
| Used in | The whole repository, except the files listed below as added |

At that commit cokactail-viewer has no list of third-party code. Its optional test in `Tests/playout/` needs the `tailrtc` folder of
cokactail or TailRemote, which is not included there or here.

### Anything else?

We compared the code we added with all of [cokactail](https://github.com/kstost/cokactail) at commit `5ccc0c6`, TailRemote at commit
`f35f252` and macism 4.0.0, looking for matching lines of 40 characters or more. The only matches were six common AppKit layout calls
in `ServerListView.swift`. This comparison cannot find code that was rewritten, or code from projects we did not compare.

The app shows the web page of the host it connects to. That page comes from the host and is not part of this repository.

## What we changed

Versions 1.0.0 to 1.0.10 are cokactail-viewer's own. Ours start at 1.1.0.

| Version | Date | What users see |
|---|---|---|
| 1.1.0 | 23 December 2026 | A server list as the start screen, with no automatic connection. Disconnecting without quitting. A Korean/English switching key for each server. Access codes separated from addresses. Own name, icon and data folder |
| 1.2.0 | 24 December 2026 | Based on cokactail-viewer 1.0.10. The name Bareum Remote Viewer. Access keys saved in the keychain, server status in the list, Korean and English text, and Bareum Remote's ports |
| 1.2.1 | 28 December 2026 | Holding Caps Lock locks uppercase typing on a remote Mac. This Mac's Caps Lock state is put back afterwards |
| 1.2.2 | 28 December 2026 | Bareum Remote can open a device in this app, with a question first and a click before typing starts. Build 19 fixes the Caps Lock hold |
| 1.2.3 | 29 December 2026 | Updated public documentation and bundle checks, added signature-checked app replacement, and made the host source link available at sign-in before remote input is enabled |
| 1.3.0 | 29 December 2026 | Added six-field sign-in support, prevented repeated automatic submissions of a saved code, and handled pending sign-in when leaving a connection |
| 1.4.0 | 29 December 2026 | Saves access codes that work, backs up and restores servers and codes in a password-protected file, and shows the server's name on the sign-in screen |

The full list is in [CHANGELOG.md](CHANGELOG.md).

### Files

Compared with cokactail-viewer `2adb4be` through Viewer 1.2.3: 73 files added, 17 modified, 2 deleted.

**Added**

- `Sources/CokacRemoteViewer/`: 26 files. `PageBridge.swift` and `RemoteSession.swift` contain code moved out of cokactail-viewer's
  `ViewerController.swift`
- `Tests/`: 24 files
- `scripts/make-icon.swift`, `scripts/rollback-list.swift`, `scripts/swap-app.c`, `scripts/install-viewer.sh`, `scripts/upstream-check.sh`
- `Packaging/AppIcon.icns`, `Packaging/Credits.html`, `Packaging/app.env`
- `.github/`: 4 files
- `CHANGELOG.md`, `CHANGELOG.ko.md`, `CONTRIBUTING.md`, `INSTALL.md`, `INSTALL.ko.md`, `NOTICE`, `ORIGIN.md`, `ORIGIN.ko.md`, `README.ko.md`, `SECURITY.md`, `TRADEMARKS.md`

**Modified**

- `Sources/CokacRemoteViewer/`: `AppDelegate.swift`, `KeyCapture.swift`, `KeyRouter.swift`, `Log.swift`, `StreamMonitor.swift`,
  `ViewerController.swift`, `main.swift`
- `Tests/KeyRouterTests/KeyRouterTests.swift`, `Tests/StreamMonitor.test.mjs`
- `build.sh`, `scripts/ensure-signing.sh`, `scripts/make-dmg.sh`, `scripts/signing.env.example`
- `.gitignore`, `Package.swift`, `Packaging/Info.plist`, `README.md`

**Deleted**

- `Packaging/CokacRemoteViewer.icns`, cokactail-viewer's icon
- `Tests/KeyRouterTests/CapsLockRemapTests.swift`

To see it for yourself:

```sh
git diff --no-renames --name-status 2adb4be01f42d0b1ad82ef227162d65c2c1d0409 HEAD
```

### What is unchanged

Identical to cokactail-viewer `2adb4be`, by `git diff`:

- `LICENSE`
- `Sources/CokacRemoteViewer/KeyMap.swift`
- `Sources/CokacRemoteViewer/CapsLockRemap.swift`. It is kept to make later merges easier, and no other code in this app uses it
- `Tests/playout/`

## Names and icons

CokacRemote, cokactail and TailRemote are names of their respective owners. Bareum Remote Viewer is **not affiliated with, endorsed by,
sponsored by or supported by** any of them. Their names are used here to state where the code comes from and what the app works with.
See [TRADEMARKS.md](TRADEMARKS.md).

- **The app contains no icon or logo file of cokactail-viewer, CokacRemote or TailRemote.** Its icon, `Packaging/AppIcon.icns`, is drawn
  by `scripts/make-icon.swift`, both of which we added in commit `9d7ffb7`.
- The web page of a TailRemote or Bareum Remote host can show TailRemote's icon. It comes from the host.
- The Swift module and the source folder are still named `CokacRemoteViewer`.

## Copyright notices, license and authorship

- `LICENSE` is byte for byte the same as in cokactail-viewer.
- The source files we modified have no copyright line at the top in cokactail-viewer either, so there was none to keep or lose.
- cokactail-viewer's disclaimer of warranty is kept in full in [README.md](README.md#original-disclaimer).
- `LICENSE` and `NOTICE` are copied into every built app.
- cokactail-viewer's 36 commits up to `2adb4be` are in this repository with their original authors and hashes.

## Source code offer

Section 13 of the AGPL 3.0 is about offering the source to people who use a modified version over a network.

- The source is at https://github.com/bareum-cloud/remote-viewer.
- **The About window of the app has a link to it** (`Packaging/Credits.html`).
- This app is used on the Mac it is installed on. It does not serve a page to others.

## What we could not confirm

- a copyright line written by the author of cokactail-viewer
- whether cokactail-viewer contains code from others beyond what it states
