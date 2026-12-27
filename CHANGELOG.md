# Changelog

Changes made in Bareum Remote Viewer to the original, [kstost/cokactail-viewer](https://github.com/kstost/cokactail-viewer).
Dates are in Korean time. Versions up to 1.0.9 are the original's; see its
[releases](https://github.com/kstost/cokactail-viewer/releases).

## 1.2.1 (build 17)

- On confirmed Mac connections, hold Caps Lock for at least half a second and release it to lock uppercase typing.
  A short press switches input sources or clears the lock. If a letter overlaps the press, the viewer uses
  the recorded time of that letter to decide before sending it. Failed host checks retry on the next press.
- Only letters typed without Command, Control or Option carry the Caps Lock modifier. The viewer restores
  the local Caps Lock state even if it changes just after switching apps. If the state cannot be read,
  short presses and other keyboard shortcuts still work.

## 1.2.0 (build 16)

- Merged CokacRemote Viewer 1.0.10 and used its F20 remap with the configured input-source shortcut.
- Added cookie-free server status checks while the server list is visible.
- Added a Caps Lock default for Mac servers and a private rollback copy of the previous server list.
- Renamed the app and added Korean and English viewer controls and login help.

## 1.1.0 (build 12) – 2026-12-23

- The TailRemote sign-in form shows where to find the six-character access code and accepts the full
  LAN / VPN address of the connected server as a paste. An address of another server is not filled in.
- The access code hint, the paste handling and the code from an address apply only to TailRemote's access
  code field. The password field of CokacRemote is left alone.
- The app requests Local Network access when it first shows the server list. If the connection stays
  in its initial state for five seconds after accepting the host's first answer, the connection screen
  points to Local Network settings and Reload.
- The About window shows the original copyright, who modified the app and when, the license and the source
  URL. The app also carries `NOTICE`.

## 1.1.0 (build 11) – 2026-12-23

The first version of Bareum Remote. Based on the original at commit
[`23a69c8`](https://github.com/kstost/cokactail-viewer/commit/23a69c8) (version 1.0.9). Later versions of the
original are not included.

### Added

- Server list as the start screen: address field, saved servers (add, edit, remove, pin) and recent servers.
- Toolbar on the remote screen: disconnect, switch server, reload.
- Korean/English switching: one press of Caps Lock sends one switch. The key sent is set for each server
  (`Control + Option + Space`, `Control + Space`, `Lang1` or plain Caps Lock).
- Host address with an access code in it (`/t/CODE` or `?token=CODE`): the code is entered in the sign-in form
  once and left out of the saved address, the log and the browsing history.
- The app refuses to connect to the Mac it runs on.
- Opening the app a second time brings the running one to the front.
- Tests for connecting and disconnecting against a fake host, the server list, Caps Lock and the build script.

### Changed

- The app does not connect on launch.
- Each connection has its own web view, which is dropped on leaving. Late messages from a connection that was
  left are ignored.
- Keys are sent only while the picture and the input channel are ready. If the channel is interrupted for a
  moment, key releases are held and sent first when it returns.
- On disconnecting and quitting, keys still held are released on the host and its session is closed. This takes
  at most two seconds.
- An address with a scheme is opened as typed. `https://` without a port means port 443.
- Page full screen is off. Only the window's own full screen is used.
- Load errors are explained in plain words. The log keeps only their type and number.
- Data moved to `~/Library/Application Support/BareumRemote/`. Log times are in Korean time.
- New name, icon and bundle identifier. `Packaging/app.env` is the only place they are set.
- `build.sh` signs ad hoc unless told otherwise, writes to `build/` only and does not install.

### Files changed in the original source

`AppDelegate.swift`, `KeyCapture.swift`, `KeyRouter.swift`, `Log.swift`, `StreamMonitor.swift`,
`ViewerController.swift`, `main.swift`, `Package.swift`, `Packaging/Info.plist`, `build.sh`, `.gitignore`,
`README.md`, `scripts/` and the tests in `Tests/`. `KeyMap.swift` and `Tests/playout/` are unchanged. Every
other file in `Sources/` is new.
