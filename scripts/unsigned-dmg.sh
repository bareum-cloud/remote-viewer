#!/bin/bash
# 인증서 없이 만든 앱을 내려받기용 DMG로 묶고, 다시 열어 안에 든 앱을 확인한다. 만든 파일의 경로를 출력한다.
#   scripts/unsigned-dmg.sh <앱 경로> <파일 이름 앞부분> <저장 폴더>
set -euo pipefail

[[ $# == 3 ]] || { echo "사용법: $0 <앱 경로> <파일 이름 앞부분> <저장 폴더>" >&2; exit 2; }
app=${1%/}
prefix=$2
out=$3
fail() { echo "오류: $*" >&2; exit 1; }

plist="$app/Contents/Info.plist"
name=$(plutil -extract CFBundleDisplayName raw "$plist")
version=$(plutil -extract CFBundleShortVersionString raw "$plist")
executable=$(plutil -extract CFBundleExecutable raw "$plist")
arch=$(lipo -archs "$app/Contents/MacOS/$executable")
[[ "$arch" == arm64 ]] || fail "arm64 전용 앱이 아니다: $arch"
[[ "$(basename "$app")" == "$name.app" ]] || fail "앱 파일 이름이 표시 이름과 다르다"

# GitHub 실행기의 공용 계정(runner)이 아닌 홈 경로가 들어 있으면 내보내지 않는다.
check_paths() {
    local found
    found=$( { LC_ALL=C grep -rahoE '/Users/[A-Za-z0-9._-]+/' "$1" || true; } | sort -u | { grep -vxE '/Users/(runner|Shared)/' || true; })
    [[ -z "$found" ]] || fail "앱 안에 개인 홈 경로가 있다"
}
check_paths "$app"
codesign --verify --deep --strict "$app"

mkdir -p "$out"
dmg="$out/$prefix-$version-macos-$arch.dmg"
[[ ! -e "$dmg" ]] || fail "이미 있다: $dmg"
work=$(mktemp -d)
mount="$work/mount"
mkdir "$mount"
trap 'hdiutil detach "$mount" -quiet >/dev/null 2>&1 || true' EXIT

# hdiutil create -srcfolder 는 완성한 이미지를 가끔 연결한 채로 남겨 그 뒤의 확인이 EAGAIN으로 실패한다.
# 빈 이미지에 직접 복사하고 연결을 푼 뒤 압축한다.
size=$(($(du -sm "$app" | cut -f 1) * 2 + 20))
hdiutil create -size "${size}m" -fs HFS+ -volname "$name $version" "$work/plain.dmg" >&2
hdiutil attach "$work/plain.dmg" -nobrowse -noautoopen -mountpoint "$mount" >&2
ditto "$app" "$mount/$name.app"
ln -s /Applications "$mount/Applications"
hdiutil detach "$mount" >&2
hdiutil convert "$work/plain.dmg" -format UDZO -o "$dmg" >&2
hdiutil verify "$dmg" >&2
hdiutil attach "$dmg" -readonly -nobrowse -noautoopen -mountpoint "$mount" >&2
packed="$mount/$name.app"
codesign --verify --deep --strict "$packed"
diff -r "$app" "$packed" >&2
[[ "$(readlink "$mount/Applications")" == /Applications ]] || fail "응용 프로그램 폴더 연결이 없다"
[[ -s "$packed/Contents/Resources/LICENSE" ]] || fail "라이선스가 없다"
compgen -G "$packed/Contents/Resources/NOTICE*" >/dev/null || fail "고지가 없다"
hdiutil detach "$mount" >&2
printf '%s\n' "$dmg"
