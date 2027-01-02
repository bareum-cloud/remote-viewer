#!/bin/bash
# 앱을 build/ 폴더에 만들고 서명한다. 설치하지 않는다.
#   ./build.sh                                  # 임시 서명(-)
#   ./build.sh "서명 신원 이름"                  # 그 인증서로 서명
#   ./build.sh "서명 신원 이름" <키체인 경로>     # 전용 키체인에 든 인증서로 서명
#   ./build.sh --local-network-test             # 별도 앱과 자료 폴더로 로컬 네트워크 허용을 시험
# SECURE_TIMESTAMP=1 이면 Apple 시각 서버의 시각을 넣는다. 공증에 필요하다(scripts/make-dmg.sh 가 쓴다).
# 임시 서명은 빌드할 때마다 달라져서 손쉬운 사용 권한을 다시 켜야 한다.
set -euo pipefail
cd "$(dirname "$0")"

# shellcheck source=Packaging/app.env
source Packaging/app.env
swift_flags=()
if [[ "${1:-}" == --local-network-test ]]; then
    shift
    APP_NAME="$APP_NAME Local Network Test"
    BUNDLE_ID="$BUNDLE_ID.local-network-test"
    DATA_FOLDER="$DATA_FOLDER-LocalNetworkTest"
    swift_flags=(-Xswiftc -DLOCAL_NETWORK_TEST)
fi
identity="${1:--}"
keychain="${2:-}"

# Command Line Tools 만 골라져 있어도 Xcode 가 있으면 그것을 쓴다.
if [[ -z "${DEVELOPER_DIR:-}" && -d /Applications/Xcode.app/Contents/Developer ]]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi

arch="${ARCH:-$(uname -m)}"
swift build -c release --arch "$arch" ${swift_flags[@]+"${swift_flags[@]}"}
bin_dir="$(swift build -c release --arch "$arch" --show-bin-path)"

# 새 폴더에 온전히 만든 뒤에만 자리를 바꾼다. 앞 빌드는 지우지 않고 build/previous/ 로 옮긴다.
stamp="$(date +%Y%m%d-%H%M%S)-$$"
stage="build/stage/$stamp"
staged="$stage/$APP_NAME.app"
app="build/$APP_NAME.app"
mkdir -p "$staged/Contents/MacOS" "$staged/Contents/Resources"
cp "$bin_dir/CokacRemoteViewer" "$staged/Contents/MacOS/$EXECUTABLE"
# 디버그 기록에는 빌드한 사람의 폴더 경로가 들어 있다.
xcrun strip -S "$staged/Contents/MacOS/$EXECUTABLE"
sed -e "s|@APP_NAME@|$APP_NAME|g" -e "s|@BUNDLE_ID@|$BUNDLE_ID|g" \
    -e "s|@DATA_FOLDER@|$DATA_FOLDER|g" -e "s|@EXECUTABLE@|$EXECUTABLE|g" \
    -e "s|@OPEN_SCHEME@|$OPEN_SCHEME|g" \
    -e "s|@VERSION@|$VERSION|g" -e "s|@BUILD_NUMBER@|$BUILD_NUMBER|g" \
    Packaging/Info.plist > "$staged/Contents/Info.plist"
plutil -lint -s "$staged/Contents/Info.plist"
if grep -q '<string>@' "$staged/Contents/Info.plist"; then
    echo "오류: Info.plist 에 채우지 못한 자리가 있습니다" >&2
    exit 1
fi
cp Packaging/AppIcon.icns "$staged/Contents/Resources/"
cp Packaging/Credits.html "$staged/Contents/Resources/"
# 앱의 모든 사본에 라이선스와 고친 사실의 고지를 넣는다(AGPL-3.0).
cp LICENSE NOTICE "$staged/Contents/Resources/"

timestamp=--timestamp=none
if [[ "${SECURE_TIMESTAMP:-0}" == 1 ]]; then timestamp=--timestamp; fi
sign=(codesign --force --options runtime "$timestamp" --sign "$identity")
if [[ -n "$keychain" ]]; then sign+=(--keychain "$keychain"); fi
"${sign[@]}" "$staged"
codesign --verify --deep --strict "$staged"

previous="build/previous/$stamp"
mkdir -p "$previous"
xcrun clang -Wall -Wextra -Werror scripts/swap-app.c -o "$stage/swap-app"
"$stage/swap-app" "$staged" "$app" "$previous/$APP_NAME.app"
if [[ ! -e "$previous/$APP_NAME.app" ]]; then rmdir "$previous"; fi
rm "$stage/swap-app"
rmdir "$stage"
echo "만들었습니다: $PWD/$app (서명: $identity)"
