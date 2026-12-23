#!/bin/bash
# 원본을 별도 복제본에 받아 합친 뒤 시험한다.
set -euo pipefail
if [[ "$#" -gt 2 ]]; then
    echo "사용법: $0 [원본 저장소] [원본 ref]" >&2
    exit 2
fi

upstream_source="${1:-https://github.com/kstost/cokactail-viewer.git}"
upstream_ref="${2:-refs/heads/main}"
repo="$(git rev-parse --show-toplevel)"
base="$(git -C "$repo" rev-parse HEAD)"
scratch="$(mktemp -d "${TMPDIR:-/tmp}/viewer-upstream.XXXXXXXX")"
trap 'find "$scratch" -depth -delete' EXIT

checkout="$scratch/checkout"
git clone --quiet --no-local --no-checkout -- "$repo" "$checkout"
git -C "$checkout" switch --quiet --detach "$base"
git -C "$checkout" fetch --no-tags -- "$upstream_source" "$upstream_ref"
incoming="$(git -C "$checkout" rev-parse 'FETCH_HEAD^{commit}')"
printf '기준 %s\n원본 %s\n' "$base" "$incoming"
if ! git -C "$checkout" -c user.name='Upstream Check' -c user.email=check@example.invalid \
        merge --no-commit --no-ff "$incoming"; then
    echo "합치지 못했습니다. 충돌 파일이 있으면 아래에 표시합니다." >&2
    git -C "$checkout" diff --name-only --diff-filter=U
    exit 1
fi

cd "$checkout"
if [[ -z "${DEVELOPER_DIR:-}" && -d /Applications/Xcode.app/Contents/Developer ]]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi
swift_result=0
node_result=0
swift test || swift_result=$?
node --test Tests/*.test.mjs || node_result=$?
printf 'Swift 종료 코드 %s\nNode 종료 코드 %s\n' "$swift_result" "$node_result"
(( swift_result == 0 && node_result == 0 ))
