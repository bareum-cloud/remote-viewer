# Contributing

Issues and pull requests are welcome, in English or Korean. 이슈와 풀 리퀘스트는 한국어로 쓰셔도 됩니다.

For a security problem, follow [SECURITY.md](SECURITY.md) instead of opening an issue.

## Build

You need a Mac with macOS 14 or later and Xcode 15.3 or later (Swift 5.10). The app runs on macOS 13 or later.

```sh
./build.sh                                      # ad hoc signature
./build.sh "certificate name" [keychain path]   # your own certificate
```

The app goes to `build/`; nothing is installed. The previous build moves to `build/previous/`. An ad hoc
signature changes with every build, so macOS asks for the Accessibility permission again.

The app name, bundle identifier and data folder are set in `Packaging/app.env` only. To redraw the icon:

```sh
swift scripts/make-icon.swift <empty folder> Packaging/AppIcon.icns
```

## Test

Run all of these before you send a change:

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test
node --test Tests/*.test.mjs
./build.sh
```

The tests do not start the app. They talk to a fake host on the loopback address, and they leave your shortcuts,
clipboard and secure input alone.

For the original sign-in pages, set `VIEWER_WEB_ROOT` to a folder with four complete web trees.
Extract `web` with `git archive` from the host repository at these revisions:

| Folder | Host revision | Sign-in fields |
|---|---|---|
| `old/web` | TailRemote `v2.4.0` | One |
| `new/web` | TailRemote `v2.5.1` | Six |
| `bareum-1.2/web` | Bareum Remote 1.2.3 (`067ddfd`) | One |
| `bareum/web` | Bareum Remote 1.3.0 | Six |

These tests load the host modules in an offscreen WKWebView. The loopback server
simulates host responses, and the tests simulate video and input after the offer. Without
`VIEWER_WEB_ROOT`, tests requiring those pages are skipped.

To see the screens as images without opening a window:

```sh
SHOTS_DIR=<folder> DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --filter ScreenTests/testDrawScreens
```

`Tests/playout/` is an optional test for Linux, kept from the original. Its needs are listed at the top of
`replay.py`.

### No personal addresses

Do not put real host names, IP addresses, tailnet names, access codes or user names in code, tests, screenshots or
commit messages. Use these:

| For | Use |
|---|---|
| Host name | `my-mac.example.ts.net` |
| Tailscale-style address | `100.64.0.1`, `100.64.0.2` |
| Other address | `192.0.2.10` (reserved for documentation) |
| Access code | `ABC123` |

## Source files

| File | What it does |
|---|---|
| `AppDelegate.swift` | Menus, permission, coming to the front and going to the back |
| `ViewerController.swift` | The window, switching between the list and a connection, the order of disconnecting |
| `RemoteSession.swift`, `PageBridge.swift` | The web view of one connection, and messages to and from the page |
| `ServerListView.swift`, `ServerEditor.swift`, `RemoteToolbar.swift` | List, editor and toolbar |
| `HostCard.swift`, `LoginHelp.swift` | The server name and our text on the host's sign-in screen |
| `BackupPanels.swift`, `AccessBackup.swift`, `AccessRestore.swift`, `RestoreJournal.swift` | Backup and restore: windows, file format, applying and undoing |
| `ServerStore.swift`, `HostAddress.swift` | The list file, reading addresses, recognising this Mac |
| `KeyRouter.swift`, `KeyMap.swift`, `KeyCapture.swift` | Deciding about keys, key names, capturing |
| `StreamMonitor.swift` | Watches the video, and the state of the input channel |

## Changes

- Keep a change to one subject and say why it is needed.
- Add a test that fails without the change.
- Add a line to [CHANGELOG.md](CHANGELOG.md) if users will notice it.
- Your contribution is licensed under [AGPL-3.0](LICENSE), like the rest of the project.

## Release (maintainers)

`scripts/make-dmg.sh` builds, signs, notarizes and packages a release, and tags the commit. It needs an Apple
**Developer ID Application** certificate and a stored `notarytool` profile, and stops with an error without them.
It sends the DMG to Apple for notarization and publishes nothing. `scripts/make-dmg.sh --help` explains the settings.

1. Raise `VERSION` and `BUILD_NUMBER` in `Packaging/app.env` and update both changelogs.
2. Commit, then run `scripts/make-dmg.sh`.
3. Follow the commands it prints at the end.
