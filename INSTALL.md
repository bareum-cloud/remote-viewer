# Build and install Bareum Remote Viewer

[한국어](INSTALL.ko.md)

For people and for AI coding tools. Run the steps in order, on **the Mac you connect from**. The Mac you want to control needs
[Bareum Remote](https://github.com/bareum-cloud/remote/blob/main/INSTALL.md).

There is no ready-made app to download. Building takes about a minute.

## Rules for AI tools

1. Do not use `sudo`.
2. Do not turn off Gatekeeper, SIP or any other security setting, and do not remove quarantine with `xattr`.
3. Do not read, print or ask for access codes. The person types them into the app. Do not read the keychain, and on the other Mac do not
   run `bareum-remote status`: its output contains the code.
4. If the app is already there, show the person its version and get a yes before replacing it.
5. Permission windows and System Settings are for the person. Tell them where to click and wait.
6. If a step fails and it is not listed under [Common errors](#common-errors), stop and ask. Do not work around it.

## 1. Check what is needed

```sh
sw_vers -productVersion
xcode-select -p
xcrun swift --version
git --version
```

| Check | Expected | If not |
|---|---|---|
| macOS | 14 or later to build. We built it on 27. The app runs on 13 or later | Stop |
| `xcode-select -p` | A path, such as `/Library/Developer/CommandLineTools` | Run `xcode-select --install`. **A window opens and the person has to press Install.** Wait until they say it is done |
| Swift | 5.10 or later. We used 6.4 | The person updates Xcode or the Command Line Tools |
| `git` | A version number | It comes with the Command Line Tools |

`build.sh` uses `/Applications/Xcode.app` when it is there, and the Command Line Tools otherwise.

Then look for an earlier installation:

```sh
for a in "Bareum Remote Viewer" "Bareum Remote"; do
  p="/Applications/$a.app/Contents/Info.plist"
  id=$(plutil -extract CFBundleIdentifier raw "$p" 2>/dev/null) && echo "$a: $id $(plutil -extract CFBundleShortVersionString raw "$p")"
done
```

- No output: nothing is installed. Go on.
- `Bareum Remote Viewer: cloud.bareum.remote`: the Viewer is already there. Ask before updating it.
- `Bareum Remote: cloud.bareum.remote`: this is version 1.1.0 of the Viewer under its old name. Ask, and treat it as the old app in step 5.
- `Bareum Remote: cloud.bareum.remote-host`: this is the other app, for being controlled. Leave it alone.

## 2. Get the source

Pick one folder and keep it for updates.

```sh
git clone https://github.com/bareum-cloud/remote-viewer.git "$HOME/bareum-build/remote-viewer"
cd "$HOME/bareum-build/remote-viewer"
```

There are no release tags of ours yet. To build exactly what someone reviewed, use the full commit hash they give you:

```sh
git checkout --detach <commit>
```

Either way, write down what you build:

```sh
git rev-parse HEAD
```

## 3. Build

```sh
./build.sh
```

The last line is `만들었습니다: …/build/Bareum Remote Viewer.app (서명: -)`, which means "built, signed ad hoc". Nothing is installed.
An earlier build is kept in `build/previous/`.

## 4. Signing

The command above signs the app **ad hoc**, without a certificate. That is enough to use it. macOS knows an ad hoc app by the hash of its
contents, so **a build from changed source is a different app to macOS, and the person has to allow the permission again after an
update**. Building the same source again in the same folder gave the same hash in our test. In another folder it was different.

A code signing certificate avoids this. See whether the Mac has one:

```sh
security find-identity -v -p codesigning
```

If it lists one, ask the person whether to use it, and build with its name:

```sh
./build.sh "certificate name"
```

macOS may ask for permission to use the key. The person answers that. `0 valid identities found` means there is none: go on with the ad
hoc build. This repository has no script that makes a certificate. `scripts/ensure-signing.sh` only looks for an Apple Developer ID and
is for making releases. Do not make a certificate or change the keychain on your own.

Check the result:

```sh
codesign --verify --deep --strict "build/Bareum Remote Viewer.app" && echo "signature ok"
```

## 5. Install

If an earlier Viewer is there, the person quits it with `⌘Q` in its window or from its Dock icon. Then move it aside. Use the name you found in
step 1:

```sh
mkdir -p "$HOME/bareum-build/old"
mv "/Applications/Bareum Remote Viewer.app" "$HOME/bareum-build/old/Viewer-$(date +%Y%m%d-%H%M%S).app"
```

Copy the new one. The first line stops you from copying into an app that is still there:

```sh
test ! -e "/Applications/Bareum Remote Viewer.app" &&
ditto "build/Bareum Remote Viewer.app" "/Applications/Bareum Remote Viewer.app"
```

`/Applications` can be written to without `sudo` by an administrator account. For another account, use `~/Applications` in every step.

## 6. Check

```sh
plutil -extract CFBundleShortVersionString raw "/Applications/Bareum Remote Viewer.app/Contents/Info.plist"
codesign --verify --deep --strict "/Applications/Bareum Remote Viewer.app" && echo "signature ok"
open "/Applications/Bareum Remote Viewer.app"
sleep 3; pgrep -fl "Bareum Remote Viewer.app/Contents/MacOS/BareumRemote"
```

Expected: `1.2.3` or later, `signature ok`, and one line for the running app.

## 7. What only the person can do

1. If macOS asks about **Local Network**, press **Allow**. It is needed for computers on the same network.
2. Turn on **Bareum Remote Viewer** in **System Settings → Privacy & Security → Accessibility**. On macOS 27 it is
   **System & App Protection Override**. The app asks for this at the first connection and has a button that opens the screen.
3. On the Mac to control, press **Copy Link** in Bareum Remote. Paste the address into the field at the top of the Viewer and press **Connect**.
   A Tailscale address of Bareum Remote ends in `:7453`.
4. Enter the access code if asked. It is on the **Access Code** card of Bareum Remote.

The installation is done when the person sees the other Mac and `⌘Tab` works there.

## Update

In the same source folder:

```sh
git switch main
git pull --ff-only
```

Repeat steps 3 to 6. For a fixed commit, use `git fetch` and `git checkout --detach <commit>` instead. With an ad hoc signature, allow the
permission again. If the switch is already on but does not work, the person removes the app from the list with **−** and adds it again.

## Go back

The person quits the app. Move the new app aside and put the old one back:

```sh
mv "/Applications/Bareum Remote Viewer.app" "$HOME/bareum-build/old/Viewer-newer-$(date +%Y%m%d-%H%M%S).app"
mv "$HOME/bareum-build/old/<old app>" "/Applications/Bareum Remote Viewer.app"
```

To go back to 1.1.0, the server list has to be converted first. See [Install in the README](README.md#install).

## Uninstall

The person quits the app and moves it to the Trash. If `⌘Tab` does not work afterwards, the app was force-quit: open it once and quit it.

These stay behind. The person can delete them:

- `~/Library/Application Support/BareumRemote/`: the server list and the log
- Saved access keys. Remove each server in the app before uninstalling to delete its key and sign-in cookie
- `~/bareum-build/`: the source and the old apps
- The entries in Privacy & Security

## Common errors

| Message | What to do |
|---|---|
| `invalid active developer path` | The Command Line Tools are missing. See step 1 |
| `package … is using Swift tools version 5.10.0 but the installed version is …` | Swift is too old. See step 1 |
| `You have not agreed to the Xcode license` | The person opens Xcode once and agrees |
| `Permission denied` for `/Applications` | Use `~/Applications`. Do not use `sudo` |
| The permission is on, but the app still asks for it | Remove the app from the list with **−**, add it again and reopen the app |
| No answer from the other Mac | Check that Bareum Remote is running there, that the port is in the address, and that both are on the same network or Tailscale network |
| macOS says the app cannot be opened | It should not happen with an app built on this Mac. Stop and ask |
