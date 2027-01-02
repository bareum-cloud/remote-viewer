# Bareum Remote Viewer

[한국어](README.ko.md)

A macOS app that connects to a Mac running [Bareum Remote](https://github.com/bareum-cloud/remote) and, while the
remote screen is in front, sends **every key** to it. `⌘Tab`, `⌘Space`, `⌘Q` and the other system shortcuts
act on the remote computer, not on your Mac. It also works with **TailRemote** and **CokacRemote** hosts.

The picture, sound, clipboard, file transfer and settings come from the host's own web page, which the app
shows in its window. The app is a viewer only: the computer you want to control needs its own host software.

| Where the other computer is | Can you connect? |
|---|---|
| On the same router (LAN) | Yes, with the host's LAN / VPN address |
| On the same VPN | Yes, with the host's LAN / VPN address |
| On the same Tailscale network, anywhere | Yes, with the host's Tailscale address |
| Elsewhere on the internet, without a VPN or Tailscale | **No.** There is no relay server. Do not open the host's port to the internet instead |

This is a modified version of [kstost/cokactail-viewer](https://github.com/kstost/cokactail-viewer), under the
same license (AGPL-3.0). See [Origin and changes](#origin-and-changes).

The app follows your Mac’s language preferences and supports Korean and English.

## Why we made it

We used kstost's cokactail-viewer. We modified it because we wanted to keep using Caps Lock, the Mac's default key for switching between Korean and English, when typing Korean on a remote Mac. A short press switches the input language on the remote Mac, and a long press locks capital letters.

We also added a server list for managing the computers you connect to.

- The app opens to the server list. You can add, edit, delete and pin servers.
- It shows recently used servers and whether each server is online.
- You can disconnect and return to the list without quitting the app.
- You can back up the server list and access codes to a file and restore them on another Mac.

We also strengthened security.

- Access codes are kept apart from addresses, in this Mac's keychain. The server list file contains no codes.
- Backup files are encrypted with a password.
- The app does not connect by itself when it opens. When another app opens a connection, input starts only after you click the remote screen.

## Download and install

Get `Bareum-Remote-Viewer-<version>-macos-arm64.dmg` from [Releases](https://github.com/bareum-cloud/remote-viewer/releases/latest). It is for a Mac with
Apple silicon and macOS 13 or later.

> [!IMPORTANT]
> We have not joined the Apple Developer Program yet. The app is only signed ad hoc and is not notarized by Apple, so macOS warns
> about an unidentified developer the first time you open it. Use it only if you are willing to override that warning yourself. GitHub
> Actions builds the file from the public code of its tag in this repository, unchanged. If you are not comfortable with this,
> [build it yourself](INSTALL.md).

1. Check that the file matches `SHA256SUMS.txt` in the release. For version 1.4.0:

   ```sh
   shasum -a 256 ~/Downloads/Bareum-Remote-Viewer-1.4.0-macos-arm64.dmg
   ```
2. Open the DMG and drag **Bareum Remote Viewer** to **Applications**.
3. Open the app once. When the warning appears, press **Done**, not **Move to Trash**. Button labels may vary by macOS version.
4. Open **System Settings → Privacy & Security**, scroll down and press **Open Anyway**. The button is there for about an hour after you
   tried to open the app. Enter your Mac login password if prompted.
5. When the warning appears again, press **Open**. After that the app opens normally.

Apple explains this in [Open a Mac app from an unknown developer](https://support.apple.com/guide/mac-help/mh40616/mac). Do not turn Gatekeeper off altogether.

**Update.** First make a backup with **Connect → Back Up Servers and Access Codes…** in the menu bar. Quit the app and replace it with the one
in the new DMG. Because of the ad hoc signature, macOS sees each new version as a different app: override the warning again and allow
Accessibility again. The new version may also be unable to read the access codes saved in the keychain, so you may have to enter them again.

There is no Viewer for Windows. On Windows, connect to Bareum Remote with a web browser.

## Install

This is how to build it from source.

**With an AI coding tool**, paste this on the Mac you connect from:

```text
Read https://github.com/bareum-cloud/remote-viewer/blob/main/INSTALL.md and build and install Bareum Remote Viewer on this Mac.
```

Bareum Remote Viewer goes on the Mac you connect from. [Bareum Remote](https://github.com/bareum-cloud/remote) goes on the Mac you
want to control.

**By hand**, follow [INSTALL.md](INSTALL.md). It has the checks, signing, going back and common errors. The app runs on macOS 13 or
later. Building it needs macOS 14 or later and Xcode or the Xcode Command Line Tools with Swift 5.10 or later. In short:

```sh
git clone https://github.com/bareum-cloud/remote-viewer.git
cd remote-viewer
./build.sh
```

This makes `build/Bareum Remote Viewer.app`. Copy it to Applications.

**Upgrading from 1.1.0.** Version 1.1.0 of this viewer was called `Bareum Remote.app`, which is now the name of the
host app. Quit the old viewer and move it out of Applications before copying the new app there. To return to 1.1.0,
quit both apps and run this from the repository before opening the earlier app. It saves the current list
as `servers.1.2-*.json` and replaces `auto` with `control-option-space` in the active list.

```sh
swift scripts/rollback-list.swift "${HOME}/Library/Application Support/BareumRemote/servers.json"
```

The build is signed ad hoc, so after an update macOS sees a different app. Turn the
Accessibility permission off and on again. To avoid that, sign with a certificate of your own:
`./build.sh "certificate name"`.

## First connection

1. **Set up the computer you want to control.** On a Mac, install [Bareum Remote](https://github.com/bareum-cloud/remote), open it
   and press **Copy Link**. You can also use a [TailRemote host](https://github.com/LewisOrton/tailremote#quick-start)
   (also for Windows and Linux) or a [CokacRemote host](https://github.com/kstost/cokactail#download); copy the
   address shown in its window. For a Tailscale address, both computers must be on the same Tailscale network,
   with [HTTPS certificates enabled](https://tailscale.com/docs/how-to/set-up-https-certificates) for that network.
   CokacRemote uses Tailscale addresses only.
2. **Paste that address** in the field at the top of Bareum Remote Viewer and press **Connect**. If the address
   contains an access code (`/t/CODE` or `?token=`), the app submits the code for you. To keep the server in the list, use
   **Add Server…** instead, then double-click the entry. Paste a code or link into **Access Key** in Add Server or Edit Server
   to save the code separately. Check the source shown below the field, since links from other addresses are accepted.
   Use Show to inspect the key, or Remove followed by Save to delete it.
3. **Allow Accessibility** when the app asks. It connects by itself once the permission is on.
4. **Sign in, if the host asks.** What to type depends on the host:

| Host | What it asks for | Where to find it |
|---|---|---|
| **Bareum Remote**, either address | An access code. Its owner can turn this off for Tailscale | The **Access Code** card in the Bareum Remote window. The LAN / VPN link already contains the code |
| TailRemote, **LAN / VPN** address | An access code | The six characters after `/t/` in the address shown in the TailRemote window on the computer you want to control |
| TailRemote, **Tailscale** address | Nothing. Your Tailscale network decides who may connect | – |
| CokacRemote | The remote password | You set it on that computer, in the CokacRemote window or with `cokacremote password` |

The six-field sign-in (Bareum Remote 1.3.0, TailRemote 2.5.1) and earlier single-field pages both work. The sign-in
screen is headed by the server's name instead of the name of the host program.

**You enter an access code once.** When a code works on a server in your list, the app saves it in the keychain and sends it for
you from then on. This covers codes you type and codes in a link pasted into the top field. If a different code is already
saved, the app usually asks before replacing it. To keep a code from being saved, connect by address without adding the
server to the list. To delete a saved code, use Access Key in Edit Server.

- A saved code is sent only when the server and its address (scheme, host and port) match, and it is never shown in the form.
  A new link takes priority.
- If the host rejects a saved code, the editor opens and automatic sign-in stops. It resumes when you sign in manually with
  that code or replace it.
- If the result is unknown, the app sends the code once more on a new connection after 60 seconds. If that is also
  unconfirmed, enter the code yourself.
- Hosts block even a correct code after several failures in a short time. After recent failures the app therefore waits
  before sending. You can still enter the code while it waits.

### Back up and restore

You can keep the server list and access codes in one password-protected file and bring them back on this Mac or another one.
Disconnect first, then open **Connect** in the menu bar.

- **Back Up Servers and Access Codes…** asks for a password of 10 or more characters and where to save the file. It names the
  servers that have no saved code.
- **Restore from Backup…** asks for the file and its password, then shows what will change. It adds missing servers and fills in
  missing or incorrect codes. Different codes are replaced only if you tick the box. Servers that are not in the backup stay.

**Anyone with the file and its password can connect to those computers.** Without the password the file cannot be opened. If a
file leaks, create new access codes on the computers you control. Codes the host rejected, sign-in cookies and recent
connections are not included.

Older TailRemote addresses use a 32-character code. If the address contains `?token=`, enter the full code after it.

You can also paste the whole LAN / VPN address into the sign-in field of Bareum Remote or TailRemote. The app submits
the code when it can read a single code and the pasted address matches the scheme, host and port of the current connection.
Otherwise it leaves the field unchanged and shows a message.

**Opening from Bareum Remote.** If Bareum Remote also runs on this Mac, its **Other Devices** tab can open a device in this
viewer. The viewer accepts only a Tailscale name with port 7453 or 7443. It asks before it opens an address that is not
in your list or replaces a connection. Click the remote screen once to start typing.

### Addresses

| You type | The app opens |
|---|---|
| `my-mac.example.ts.net:7453` | `https` (Bareum Remote) |
| `my-mac.example.ts.net:7443` | `https` (TailRemote) |
| `my-mac.example.ts.net` | `https`, port 7443. **For Bareum Remote, add `:7453`** |
| `192.0.2.10:7454` | `http` (Bareum Remote LAN) |
| `192.0.2.10:7444` | `http` (the LAN / VPN mode of TailRemote) |
| `https://my-mac.example.ts.net` | Exactly that (port 443) |
| `http://192.0.2.10:7444/t/CODE` | The address only. The code is entered in the sign-in form once |

The LAN / VPN mode uses plain `http`. The sign-in is not encrypted, so use it only on a network you trust or
inside a VPN.

The app refuses to connect to the Mac it runs on, because every key would come back to it without end.

### On the remote screen

- Keys go to the remote computer, so use the **mouse** for the toolbar and the menus of this app. In full
  screen, move the pointer to the top edge.
- **Disconnect** in the toolbar returns to the server list.
- **`⌃⌥⇧⌘⎋`** (Control + Option + Shift + Command + Escape) gives the keyboard back to your Mac and hides the app.
- If the connection screen says "The connection did not start", allow Local Network
  access if prompted or check **System Settings → Privacy & Security → Local Network**. Then click
  **Reload** in the toolbar.
- If the picture freezes after connecting, choose **View → Show Video Again**.
- A short **Caps Lock** press switches between Korean and English on the remote computer. Choose the key it sends for
  each server. The Mac default, **Caps Lock**, uses Control + Option + Space until the host reports Caps Lock support.
  **Send Raw Caps Lock** sends the Caps Lock key itself. Windows defaults to Lang1.
- When remote input becomes ready, the viewer checks `/api/status` using the current signed-in session.
  If the check fails, it tries again the next time you press Caps Lock. Once the host is confirmed as a Mac,
  hold **Caps Lock** for at least half a second and release it. **Caps Lock On** appears when you release the key.
  A short press or ending capture clears the lock. Only short presses work on Windows or while the host type is unknown.
- If you press a letter before releasing Caps Lock, the viewer switches input sources or unlocks if less than half a
  second has passed. From half a second onward it keeps the current lock state and sends the letter.
  Letters pressed without Command, Control or Option carry the Caps Lock modifier while locked, including on release.
- The viewer restores the local Caps Lock state it found when capture began. The final restore happens when capture
  ends. If you switch apps with Caps Lock held down, macOS may turn on Caps Lock afterward.
  If it cannot read the local state, restoration and uppercase locking are unavailable. Short presses and other keys
  still work. If you force quit before restoration, you may need to change the state back manually on your Mac.
- Pressing Caps Lock can also switch the input source on the Mac running the viewer if its macOS setting is enabled.

In the server list, `↑` `↓` select, `Return` connects, `Delete` removes, `⌘N` adds, `⌘E` edits and `⌘P` pins.

While the app is active and the server list is visible, it checks entered server addresses every 15 seconds.
The check uses `GET /api/status` without cookies and accepts plain HTTP for addresses entered with that scheme.

## Permissions

| Permission | Why |
|---|---|
| **Accessibility** | macOS handles shortcuts such as `⌘Tab` before any app sees them. Only an app with this permission can take them first. Without it the app shows the server list but does not connect. On macOS 27 this screen is called **System & App Protection Override** |
| **Local Network** | The app requests this the first time it shows the server list after launch. If macOS 15 or later prompts you, allow access to connect to computers on your local network. You can change it in System Settings → Privacy & Security → Local Network |

Both are in System Settings → Privacy & Security.

## How keys are handled

The app takes the keyboard only while all of these are true: it is the front app, its window has the keyboard,
the remote picture is showing, and no dialog of its own is open. In the server list, in the sign-in form and in
every other app, your Mac gets the keys as usual.

- **Private API.** While it holds the keyboard, the app turns macOS system shortcuts off with
  `CGSSetSymbolicHotKeyEnabled`, a function Apple does not document. It turns them back on as soon as it lets
  go. A macOS update can break this, and an app that uses it cannot be on the Mac App Store.
- **After a crash.** The app restores the shortcuts while it crashes. If it was force-quit, it restores them
  the next time it starts. If `⌘Tab` stops working, open the app once and quit it.
- **Secure input.** When another app, such as a password manager, holds macOS secure input, a global shortcut
  of a third app can act first. The app shows a warning under the window title while this lasts.
- **Not captured.** The power button, Touch ID and the Caps Lock light. Keys the host does not know, such as
  brightness, are dropped.

**Clipboard.** The host's page keeps the two clipboards in step. It can read the text on your Mac's clipboard only
while the remote screen is in front. It can write to your Mac's clipboard for as long as you are connected, even
while the app is in the background.

## Where your data is

| Place | What |
|---|---|
| `~/Library/Application Support/BareumRemote/servers.json` | Server names and addresses, and recent addresses |
| `~/Library/Application Support/BareumRemote/access-limits.json` | Addresses and times of recent sign-in attempts, without codes |
| `~/Library/Application Support/BareumRemote/log.txt`, `log.previous.txt` | A diagnostic log, up to about 5 MiB each |
| `cloud.bareum.remote` in `~/Library/WebKit` and `~/Library/Caches`, `~/Library/HTTPStorages/cloud.bareum.remote.binarycookies` | The host page's own data, including the sign-in cookie |
| `~/Library/Preferences/cloud.bareum.remote.plist` | Window position, and which system shortcuts to restore |
| `~/Downloads` | Files you receive from the host |

- The app itself sends nothing to us or to anyone else. It has no telemetry and no update check.
- Saved access keys, rejection flags, and the IDs and times of pending requests live in this Mac’s file-based login keychain. The self-signed build lacks an
  app access group for the data protection keychain. The file keychain trusts only the creating app by default
  and must be unlocked. Codes are kept out of the server list, its copies and the app log.
  A backup file you create contains them in encrypted form (PBKDF2-HMAC-SHA256 with 600,000 rounds, AES-256-GCM).
- Even if no code is saved, the host's sign-in cookie stays on this Mac. TailRemote’s `tr_direct` cookie contains
  the code itself for up to a year. Bareum Remote's cookie holds a value derived from the code for up to 30 days.
  Removing a key or server, or changing its address, disconnects from the old host and clears that cookie.
  Other ports on the same host are signed out too.
- The log has no clipboard text and no ordinary typing. It does have **host names, shortcuts you pressed, and
  the path of the app**. Hide those before you share it.

`servers.json` can be written by hand. Only `name` and `address` are required:

```json
{"servers": [
  {"name": "Studio", "address": "https://my-mac.example.ts.net:7453/", "pinned": true},
  {"name": "Laptop", "address": "my-pc.example.ts.net", "kind": "windows", "languageKey": "lang1"}
]}
```

`kind` is `mac` or `windows`. `languageKey` is `auto`, `control-option-space`, `control-space`, `lang1` or `caps-lock`.

## Origin and changes

The original is [kstost/cokactail-viewer](https://github.com/kstost/cokactail-viewer) by Seungtae Kim
([kstost](https://github.com/kstost)), taken at commit
[`2adb4be`](https://github.com/kstost/cokactail-viewer/commit/2adb4be) (version 1.0.10). The original commit
history is kept in this repository. The original author does not endorse or support this version.

Bareum Cloud (바름클라우드) has modified it since **23 December 2026**. The main changes up to version 1.4.0:

- A server list is the start screen, with pinned and recent servers. The app no longer connects on launch.
- You can disconnect and go back to the list without quitting. Each connection gets a new web view.
- The keyboard shortcut sent for Korean/English switching is configurable per server.
- An access code inside an address is separated from it and is not saved with it. A code that works on a listed server is saved in the keychain instead.
- The server list and access codes can be backed up to a password-protected file and restored.
- Six-field sign-in works alongside the earlier single-field pages, and the sign-in screen shows the server's name.
- The list shows whether each server is on.
- Holding Caps Lock locks uppercase typing on a remote Mac.
- Bareum Remote's ports are recognised, and Bareum Remote can open a device in this app.
- The app refuses to connect to the Mac it runs on.
- Keys are sent only while the picture and the input channel are both ready.
- Page full screen is off; the window's own full screen is used.
- Only one copy of the app runs at a time.
- The app has its own name, icon, bundle identifier and data folder.

[CHANGELOG.md](CHANGELOG.md) ([한국어](CHANGELOG.ko.md)) has the full list, [ORIGIN.md](ORIGIN.md) the exact
sources, commits and changed files, and [NOTICE](NOTICE) the copyright notices.

## Names

Bareum Remote Viewer and [Bareum Remote](https://github.com/bareum-cloud/remote) are made by Bareum Cloud. This project is **not affiliated with, endorsed by or supported by TailRemote,
CokacRemote or Tailscale**. Those names belong to their owners and appear here only to say what the app works
with. See [TRADEMARKS.md](TRADEMARKS.md).

## Contributing and security

[CONTRIBUTING.md](CONTRIBUTING.md) explains how to build and test. Report security problems privately, as
described in [SECURITY.md](SECURITY.md).

## License

[GNU Affero General Public License v3.0](LICENSE), the same as the original. Every built app includes
`LICENSE` and `NOTICE` in `Contents/Resources/`.

### Original disclaimer

> CokacRemote Viewer is provided free of charge, "AS IS", without warranty of any kind, either express or implied. The software may contain bugs, errors, security vulnerabilities, or other defects and is not guaranteed to operate correctly, reliably, or securely under all circumstances.
>
> **Use this software entirely at your own risk.**
>
> To the maximum extent permitted by applicable law, the developers and contributors shall not be held liable for any damages or losses arising from the use of or inability to use this software, including but not limited to data loss, data corruption, privacy breaches, unauthorized access, unintended remote actions, system failures, financial losses, business interruptions, or any other direct, indirect, incidental, or consequential damages.
>
> Users are responsible for maintaining appropriate backups, implementing adequate security measures, and ensuring that the software is suitable for their intended use.
