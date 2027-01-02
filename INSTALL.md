# Build and install Bareum Remote Viewer

[한국어](INSTALL.ko.md)

For people and for AI coding tools. Run the steps in order, on **the Mac you connect from**. The Mac you want to control needs
[Bareum Remote](https://github.com/bareum-cloud/remote/blob/main/INSTALL.md).

This guide builds the app from source. Building takes about a minute. To use the installer file instead, see the
[README](README.md#download-and-install).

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

Then look for an earlier installation in both locations:

```sh
for d in /Applications "$HOME/Applications"; do
  for a in "Bareum Remote Viewer" "Bareum Remote"; do
    p="$d/$a.app/Contents/Info.plist"
    id=$(plutil -extract CFBundleIdentifier raw "$p" 2>/dev/null) || continue
    version=$(plutil -extract CFBundleShortVersionString raw "$p") || continue
    printf '%s: %s %s\n' "$d/$a.app" "$id" "$version"
  done
done
```

- No output means nothing was found in these folders.
- A Viewer has bundle ID `cloud.bareum.remote`. The app named `Bareum Remote.app` with this ID is Viewer 1.1.0.
  Show the person its path and version and get their agreement before updating. Use its folder in step 5.
- `cloud.bareum.remote-host` is the host app. Leave it alone.

## 2. Get the source

Pick one folder and keep it for updates.

```sh
git clone https://github.com/bareum-cloud/remote-viewer.git "$HOME/bareum-build/remote-viewer"
cd "$HOME/bareum-build/remote-viewer"
```

To build exactly what someone reviewed, use the full commit hash they give you.
The source of a downloadable file is the tag of its release, such as `v1.4.0`:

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

If an earlier Viewer is there, the person quits it with `⌘Q` in its window or from its Dock icon. Use the folder found in step 1.
For a fresh installation, use `/Applications` with an administrator account, or `$HOME/Applications` otherwise.

If the chosen folder is `$HOME/Applications`, change the first line below to `applications_dir="$HOME/Applications"`.
Use the same value in the following steps.

```sh
applications_dir="/Applications"
bash scripts/install-viewer.sh "build/Bareum Remote Viewer.app" "$applications_dir"
```

The script copies the app to a new folder on the same volume and verifies its signature before replacing the existing app.
For Viewer 1.1.0 it puts the new app in place before moving the old name aside. If the script prints `Previous app:`, keep that full
path for rollback. Backups are in hidden folders named `.bareum-viewer-install.…` next to the app.

## 6. Check

```sh
installed_app="$applications_dir/Bareum Remote Viewer.app"
plutil -extract CFBundleShortVersionString raw "$installed_app/Contents/Info.plist"
codesign --verify --deep --strict "$installed_app" && echo "signature ok"
open "$installed_app"
sleep 3; pgrep -fl "Bareum Remote Viewer.app/Contents/MacOS/BareumRemote"
```

Expected: `1.4.0` or later, `signature ok`, and one line for the running app.

## 7. What only the person can do

1. If macOS asks about **Local Network**, press **Allow**. It is needed for computers on the same network.
2. Turn on **Bareum Remote Viewer** in **System Settings → Privacy & Security → Accessibility**. On macOS 27 it is
   **System & App Protection Override**. The app asks for this at the first connection and has a button that opens the screen.
3. On the Mac to control, press **Copy Link** in Bareum Remote. Paste the address into the field at the top of the Viewer and press **Connect**.
   A Tailscale address of Bareum Remote ends in `:7453`.
4. Enter the access code if asked. It is on the **Access Code** card of Bareum Remote.

The installation is done when the person sees the other Mac and `⌘Tab` works there.

## Update

First the person disconnects and makes a backup with **Connect → Back Up Servers and Access Codes…** in the menu bar (1.4.0 or later).
The person chooses the password. An AI tool does not ask for it and does not open the backup file.

In the same source folder:

```sh
git switch main
git pull --ff-only
```

Repeat steps 3 to 6. For a fixed commit, use `git fetch` and `git checkout --detach <commit>` instead. With an ad hoc signature, allow the
permission again. If the switch is already on but does not work, the person removes the app from the list with **−** and adds it again.

A new ad hoc build may be unable to read the saved access codes. If macOS asks about keychain access, the person answers. If the app
reports a keychain error, the codes may have to be entered again.

## Go back

The person quits the app. If you are in a new shell, set `applications_dir` to the folder used in step 5. Use the full path after
`Previous app:`, including the original app name:

```sh
bash scripts/install-viewer.sh "<previous app path>" "$applications_dir"
```

If a restore was left unfinished in 1.4.0, open 1.4.0 once so it can undo it before you switch to an earlier version. Earlier versions
cannot open backup files.

To go back to 1.1.0, convert the server list first. See [Install in the README](README.md#install).

## Uninstall

The person quits the app and moves it to the Trash. If `⌘Tab` does not work afterwards, the app was force-quit: open it once and quit it.

These stay behind. The person can delete them:

- `~/Library/Application Support/BareumRemote/`: the server list and the log
- Saved access keys. Remove each server in the app before uninstalling to delete its key and sign-in cookie
- `.bareumbackup` files you made
- `~/bareum-build/`: the source
- The previous apps in `.bareum-viewer-install.…` folders next to the installed app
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
| macOS says the app cannot be opened | It should not happen with an app built on this Mac. Stop and ask. For a downloaded app, the person opens it by following the [README](README.md#download-and-install) |
