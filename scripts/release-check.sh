#!/bin/bash
# 릴리스를 만들기 전에 태그, 소스의 버전, 커밋의 출처와 안내 글을 확인한다. 맞으면 버전을 출력한다.
# release-check/ 가지에서는 태그와 커밋의 출처를 빼고 확인한다.
set -euo pipefail
cd "$(dirname "$0")/.."
fail() { echo "오류: $*" >&2; exit 1; }

# shellcheck source=Packaging/app.env
source Packaging/app.env
version=$VERSION
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "소스의 버전을 읽지 못했다: $version"
[[ -s "docs/releases/v$version.md" ]] || fail "docs/releases/v$version.md 가 없다"
grep -q "^## $version " CHANGELOG.md || fail "변경 기록에 $version 이 없다"

if [[ "${GITHUB_REF_TYPE:-}" == tag ]]; then
    [[ "$GITHUB_REF_NAME" == "v$version" ]] || fail "태그 $GITHUB_REF_NAME 과 소스의 버전 $version 이 다르다"
    found=
    while IFS= read -r branch; do
        if git merge-base --is-ancestor HEAD "$branch"; then found=$branch; break; fi
    done < <(git for-each-ref --format='%(refname)' refs/remotes/origin/main 'refs/remotes/origin/hotfix/*')
    [[ -n "$found" ]] || fail "태그한 커밋이 main 이나 hotfix 가지에 없다"
fi
printf '%s\n' "$version"
