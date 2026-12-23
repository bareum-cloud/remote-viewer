#!/bin/bash
# Builds the app, signs and notarizes it, and prepares a release in dist/: the DMG, its
# checksum, release notes and a git tag. Nothing is pushed or uploaded except the DMG to
# Apple's notary service; the commands for publishing are printed at the end.
#
# The app is distributed under AGPL-3.0, so a release is always built from a commit and
# tagged: that tag is the corresponding source of the binary.
set -euo pipefail

usage() {
    printf '%s\n' \
        "Usage: scripts/make-dmg.sh" \
        "" \
        "Builds, signs and notarizes the app and prepares a release in dist/." \
        "The version comes from Packaging/Info.plist and must be newer than the last tag." \
        "Everything must be committed first." \
        "" \
        "Needs an Apple Developer ID Application certificate and a notarytool profile." \
        "" \
        "Settings (environment, or scripts/signing.env for the first two):" \
        "  SIGN_IDENTITY=<name>    \"Developer ID Application: ...\"; not needed if there is only one" \
        "  NOTARY_PROFILE=<name>   profile made with: xcrun notarytool store-credentials" \
        "  ALLOW_SAME_VERSION=1    rebuild a version that is already tagged, from its commit" \
        "  NO_TAG=1                do not create the git tag"
}

case "${1:-}" in
    "") ;;
    -h|--help) usage; exit 0 ;;
    *) echo "error: unknown argument: $1" >&2; usage >&2; exit 2 ;;
esac

fail() { echo "error: $*" >&2; exit 1; }

cd "$(dirname "$0")/.."
# shellcheck source=Packaging/app.env
source Packaging/app.env
plist=Packaging/Info.plist

# ---- 1. Checks, before anything slow ----
[[ "$(uname -s)" == Darwin ]] || fail "this script must run on a Mac"
# shellcheck source=scripts/ensure-signing.sh
source scripts/ensure-signing.sh

if [[ -n "$(git status --porcelain)" ]]; then
    git status --short >&2
    fail "there are uncommitted changes. A release must match a commit, so commit them first"
fi

version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$plist")"
build="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$plist")"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "the version in $plist must look like 1.2.3 (got: $version)"
[[ "$build" =~ ^[0-9]+$ ]] || fail "CFBundleVersion in $plist must be a whole number (got: $build)"
grep -q "^## $version " CHANGELOG.md || fail "CHANGELOG.md has no section for $version"

# git@github.com:owner/name.git and https://github.com/owner/name.git -> owner/name
repo="$(git remote get-url origin | sed -E 's#^(git@github\.com:|https://github\.com/)##; s#\.git$##')"
[[ "$repo" =~ ^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$ ]] || fail "origin is not a GitHub repository"
repo_url="https://github.com/$repo"

tag="v$version"
commit="$(git rev-parse HEAD)"
arch="${ARCH:-$(uname -m)}"
git fetch --quiet --tags origin || fail "could not read the tags on origin"
if git rev-parse -q --verify "refs/tags/$tag" >/dev/null; then
    [[ "${ALLOW_SAME_VERSION:-0}" == 1 ]] ||
        fail "$tag already exists. Raise the version in $plist (or set ALLOW_SAME_VERSION=1)"
    [[ "$(git rev-parse "$tag^{commit}")" == "$commit" ]] ||
        fail "$tag points at another commit; a rebuilt release must come from the tagged commit"
else
    newest="$({ git tag --list 'v[0-9]*'; echo "$tag"; } | sort -V | tail -n 1)"
    [[ "$newest" == "$tag" ]] || fail "$tag is older than the existing tag $newest"
fi
echo "Releasing $APP_NAME $version (build $build) from commit ${commit:0:7}"
echo "Signing with: $SIGN_IDENTITY"

# ---- 2. Tests ----
if [[ -z "${DEVELOPER_DIR:-}" && -d /Applications/Xcode.app/Contents/Developer ]]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi
swift test
command -v node >/dev/null || fail "node is needed to run Tests/*.test.mjs"
node --test Tests/StreamMonitor.test.mjs Tests/ViewerHelp.test.mjs Tests/BuildSwap.test.mjs

# ---- 3. Build and sign the app ----
ARCH="$arch" SECURE_TIMESTAMP=1 ./build.sh "$SIGN_IDENTITY"
app="build/$APP_NAME.app"
[[ -s "$app/Contents/Resources/LICENSE" ]] || fail "LICENSE is missing from the app; every copy must carry it"
[[ -s "$app/Contents/Resources/NOTICE" ]] || fail "NOTICE is missing from the app; every copy must carry it"
signature="$(codesign -dv --verbose=2 "$app" 2>&1)"
[[ "$signature" == *"Authority=Developer ID Application:"* ]] || fail "the app is not signed with a Developer ID certificate"
[[ "$signature" == *"Timestamp="* ]] || fail "the app's signature has no secure timestamp"
[[ "$signature" == *"(runtime)"* ]] || fail "the app is not signed with the hardened runtime"

# ---- 4. DMG and notarization ----
mkdir -p dist
dmg="dist/$EXECUTABLE-$version-$arch.dmg"
# A small copy in the system's temporary folder; macOS clears that folder by itself.
stage="$(mktemp -d)"
ditto "$app" "$stage/$APP_NAME.app"
ln -s /Applications "$stage/Applications"
hdiutil create -volname "$APP_NAME" -srcfolder "$stage" -ov -format UDZO "$dmg" >/dev/null
codesign --force --timestamp --sign "$SIGN_IDENTITY" "$dmg"
echo "Sending $dmg to Apple for notarization..."
xcrun notarytool submit "$dmg" --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$dmg"
spctl --assess --type open --context context:primary-signature --verbose "$dmg"

[[ -z "$(git status --porcelain)" ]] || fail "the build changed tracked files; the release would not match commit ${commit:0:7}"

# ---- 5. Checksum, release notes, tag ----
name="$(basename "$dmg")"
(cd dist && shasum -a 256 "$name" > SHA256SUMS.txt)
notes="dist/RELEASE_NOTES-$version.md"
{
    # The section of this version, without its heading, up to the next one.
    awk -v start="## $version " 'index($0, start) == 1 { on = 1; next } /^## / { on = 0 } on' CHANGELOG.md
    printf '%s\n' \
        "" \
        "### Install" \
        "" \
        "Requires macOS $(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$plist") or later ($arch)." \
        "Open \`$name\` and drag $APP_NAME to Applications. The app is signed and notarized." \
        "The [README]($repo_url/blob/$tag/README.md) explains the first connection." \
        "" \
        "SHA-256: \`$(cut -d ' ' -f 1 dist/SHA256SUMS.txt)\`" \
        "" \
        "### Source code" \
        "" \
        "Built from [\`$tag\`]($repo_url/tree/$tag) (commit \`$commit\`). That tag is the complete" \
        "corresponding source of this app, under the GNU Affero General Public License v3.0." \
        "The license is also inside the app, in \`Contents/Resources/LICENSE\`."
} > "$notes"

if [[ "${NO_TAG:-0}" == 1 ]]; then
    echo "Not tagging (NO_TAG=1)."
elif ! git rev-parse -q --verify "refs/tags/$tag" >/dev/null; then
    git tag -a "$tag" -m "$APP_NAME $version"
    echo "Tagged ${commit:0:7} as $tag"
fi

printf '%s\n' "" \
    "Ready: $dmg, dist/SHA256SUMS.txt, $notes" \
    "Nothing has been published. To publish:" \
    "  git push origin HEAD $tag" \
    "  gh release create $tag --repo $repo --title \"$APP_NAME $version\" --notes-file \"$notes\" \"$dmg\" dist/SHA256SUMS.txt"
