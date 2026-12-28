# Security

## Report a problem

Please do not open a public issue for a security problem. Use GitHub's private report instead:

**[Report a vulnerability](https://github.com/bareum-cloud/remote-viewer/security/advisories/new)**
(the repository's **Security** tab → **Report a vulnerability**)

Only you and the maintainers can see it. Please include:

- the app version (app menu → **About Bareum Remote Viewer**) and the macOS version
- what happens, and the steps to make it happen
- which host you use (Bareum Remote, TailRemote or CokacRemote) and its version

Leave out access codes, passwords, cookies and real host names. Use made-up ones such as `my-mac.example.ts.net`.

이 문서의 신고는 한국어로 쓰셔도 됩니다.

## Supported versions

Fixes go into the latest version only.

## What belongs here

This app takes over the keyboard and shows a remote computer, so these matter most:

- keys reaching the wrong computer, or being captured when they should not be
- system shortcuts left switched off after the app lets go of the keyboard
- an access code ending up in the log, the server list or the browsing history
- clipboard text handed to the host while the app is in the background
- a host page doing something on your Mac beyond showing the remote screen

Problems in the host software go to its own project:
[Bareum Remote](https://github.com/bareum-cloud/remote/security/advisories/new),
[TailRemote](https://github.com/LewisOrton/tailremote) or [CokacRemote](https://github.com/kstost/cokactail).

## Known limits

These are known and described in the [README](README.md):

- The LAN / VPN mode of Bareum Remote and TailRemote uses plain `http`. The app does not add encryption to it.
- The sign-in cookie set by the host stays on your Mac, in the app's web data.
- While another app holds macOS secure input, a global shortcut of a third app can act first.
