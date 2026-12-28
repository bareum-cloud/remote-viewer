#!/bin/bash
set -euo pipefail

if [[ $# != 2 ]]; then
    printf 'Usage: %s <Viewer.app> <applications directory>\n' "$0" >&2
    exit 2
fi
repo=$(cd "$(dirname "$0")/.." && pwd)
source "$repo/Packaging/app.env"
source_app=$1
name=${source_app##*/}
case "$name" in
    "$APP_NAME.app") other_name="Bareum Remote.app" ;;
    "Bareum Remote.app") other_name="$APP_NAME.app" ;;
    *) printf 'Unexpected Viewer app name: %s\n' "$name" >&2; exit 2 ;;
esac

is_viewer() {
    [[ -d "$1" && ! -L "$1" ]] &&
        [[ "$(plutil -extract CFBundleIdentifier raw "$1/Contents/Info.plist")" == "$BUNDLE_ID" ]]
}
if ! is_viewer "$source_app"; then
    printf 'Not a Viewer bundle: %s\n' "$source_app" >&2
    exit 2
fi
mkdir -p "$2"
applications=$(cd "$2" && pwd -P)
output="$applications/$name"
other="$applications/$other_name"
if [[ -e "$output" || -L "$output" ]] && ! is_viewer "$output"; then
    printf 'A different app occupies %s\n' "$output" >&2
    exit 2
fi

stage=$(mktemp -d "$applications/.bareum-viewer-install.XXXXXX")
staged="$stage/$name"
previous="$stage/previous"
mkdir "$previous"
ditto "$source_app" "$staged"
codesign --verify --deep --strict "$staged"
xcrun clang -Wall -Wextra -Werror "$repo/scripts/swap-app.c" -o "$stage/swap-app"
"$stage/swap-app" "$staged" "$output" "$previous/$name"
if [[ -d "$previous/$name" ]]; then
    printf 'Previous app: %s\n' "$previous/$name"
fi

# 이름이 바뀌는 경우 먼저 새 위치에 놓는다. 여기서 실패해도 설치된 앱은 남는다.
if [[ -d "$other" && ! -L "$other" ]] && is_viewer "$other"; then
    mv "$other" "$previous/$other_name"
    printf 'Previous app: %s\n' "$previous/$other_name"
fi
printf 'Installed %s\n' "$output"
