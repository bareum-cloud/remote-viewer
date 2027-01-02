# Changelog

[한국어](CHANGELOG.ko.md)

Changes made in Bareum Remote Viewer to the original, [kstost/cokactail-viewer](https://github.com/kstost/cokactail-viewer).
Dates are in Korean time. Versions up to 1.0.10 are the original's; see its
[releases](https://github.com/kstost/cokactail-viewer/releases).

## 1.4.0 (build 22) – 2026-12-29

- The Connect menu can back up servers and access codes to a password-protected file and restore them. Before restoring, it shows
  how many servers will be added, how many codes will be filled in and how many differ. If the app quits during a restore, the
  next launch undoes it and says so.
- The sign-in screen shows the server's name instead of the host program's, with the title and button in the app's language.
- **Changed: a code that works on a listed server is saved in the keychain without asking.** This covers typed codes and codes from
  links. If a different code is saved, the app usually asks first. To avoid saving, connect by address without adding the server.
- If the result of a saved code is unknown, the app sends it once more on a new connection after 60 seconds. It waits longer
  after repeated failures or when the host asks it to.
- Changing the address in the editor clears a code that belongs to another address. Pasting a link into the address field moves
  its code to Access Key.
- Adding an unlisted server after connecting also fills in the code that worked.
- Entering a rejected or unconfirmed code again in the editor resumes automatic sign-in.
- A very long server name no longer makes the connection screen wider than the window.
- The message for a refused connection no longer names a specific product.
- Releases have a ready-made app, built by GitHub Actions and signed ad hoc. Builds no longer contain the folder path of the person who built them.

## 1.3.0 (build 21) – 2026-12-29

- Supports the six-field sign-in in Bareum Remote 1.3.0 and TailRemote 2.5.1, as well as earlier single-field pages. Saved codes and codes from connection links stay out of the form.
- Sends a saved code automatically only once per connection. If the host rejects it or the result is unknown, automatic use is paused, including for links with that same code.
- Sends codes entered by hand or supplied in a connection link even if the keychain cannot be read or updated.
- Waits briefly for a pending sign-in result when leaving a connection and records the result if it arrives in time.

## 1.2.3 (build 20) – 2026-12-29

- Updated the public documentation and the CI checks for the license, notice and version in the Viewer bundle.
- The installer verifies the replacement app before swapping it into place and can migrate the app installed under the 1.1.0 name.
- A person can open the host's source link from the Viewer sign-in screen while remote input is still waiting for a click on the remote screen.

## 1.2.2 (build 19) – 2026-12-28

- Fixed Caps Lock hold timing so a long press turns on uppercase lock on supported Mac connections.

## 1.2.2 (build 18) – 2026-12-28

- Bareum Remote can open a device in Viewer. The request accepts only a Tailscale host name and
  remote port. Viewer connects over HTTPS and uses the saved server's usual sign-in settings.
- Viewer checks for a connection to this Mac before switching. It asks before opening an unsaved
  address or replacing a connection, including one still in progress.
- For a connection opened from another app, click the remote screen to enable keyboard input,
  Caps Lock and paste. Connections started from the server list work as before.
- No input goes to the remote computer while Viewer asks about switching. Cancel returns to the current connection.

Known issue in this build: holding Caps Lock only switches between Korean and English. Fixed in build 19.

## 1.2.1 (build 17) – 2026-12-28

- On confirmed Mac connections, hold Caps Lock for at least half a second and release it to lock uppercase typing.
  An overlapping letter counts as a short press within half a second. After that, the current lock stays in effect.
  Failed host checks retry on the next press.
- Letter releases keep the Caps Lock modifier from their press. The final local restore happens when capture ends.
  If Caps Lock is still held when switching apps, macOS may turn it on afterward. If the local state cannot be read,
  short presses and other keyboard shortcuts still work.
- This Mac's Caps Lock state is no longer sent to the remote computer.

Known issue in this build: holding Caps Lock only switches between Korean and English. Fixed in build 19.

## 1.2.0 (build 16) – 2026-12-24

- Merged CokacRemote Viewer 1.0.10. Its Caps Lock to F20 remap is not used, so this Mac's key mapping is left alone.
- An access key can be saved for each server in this Mac's keychain and is entered at the next sign-in. Viewer offers to
  save a code typed for a saved server and opens Edit Server when a saved code is rejected.
- Removing a key or server, or changing its address, disconnects from that host and clears its sign-in cookies.
- Recognizes Bareum Remote's ports. An address with LAN port 7454 and no scheme opens over HTTP.
- Added cookie-free server status checks while the server list is visible.
- Added a Caps Lock default for Mac servers and a private rollback copy of the previous server list.
- Renamed the app and added Korean and English viewer controls and login help.

Known issue: if this Mac uses Caps Lock to switch to and from ABC, pressing it while connected can also switch this
Mac's input source.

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
