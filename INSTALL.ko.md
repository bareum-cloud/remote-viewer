# Bareum Remote Viewer 빌드하고 설치하기

[English](INSTALL.md)

사람과 AI 코딩 도구가 함께 읽는 안내입니다. **접속하는 쪽 Mac**에서 순서대로 실행하십시오. 조작할 Mac에는
[Bareum Remote](https://github.com/bareum-cloud/remote/blob/main/INSTALL.ko.md)를 설치합니다.

이 안내는 소스에서 빌드하는 방법입니다. 빌드에는 1분쯤 걸립니다. 설치 파일을 받아 쓰려면 [README](README.ko.md#내려받아-설치하기)를
보십시오.

## AI 도구가 지킬 것

1. `sudo`를 쓰지 않습니다.
2. Gatekeeper, SIP 같은 보안 설정을 끄지 않고, `xattr`로 격리를 떼지 않습니다.
3. 접속 코드를 읽거나 출력하거나 묻지 않습니다. 코드는 사람이 앱에 넣습니다. 키체인을 읽지 않고, 상대 Mac에서
   `bareum-remote status`를 실행하지 않습니다. 출력에 코드가 들어 있습니다.
4. 이미 있는 앱은 버전을 보여 주고 허락을 받은 뒤에 바꿉니다.
5. 권한 창과 시스템 설정은 사람이 누릅니다. 어디를 누르는지 알려 주고 기다립니다.
6. 실패했는데 [흔한 오류](#흔한-오류)에 없으면 멈추고 묻습니다. 우회하지 않습니다.

## 1. 필요한 것 확인하기

```sh
sw_vers -productVersion
xcode-select -p
xcrun swift --version
git --version
```

| 확인할 것 | 나와야 하는 값 | 아니면 |
|---|---|---|
| macOS | 빌드하려면 14 이상. 저희는 27에서 빌드했습니다. 앱은 13 이상에서 실행됩니다 | 멈춥니다 |
| `xcode-select -p` | `/Library/Developer/CommandLineTools` 같은 경로 | `xcode-select --install`을 실행합니다. **창이 뜨면 사람이 설치를 눌러야 합니다.** 끝났다고 할 때까지 기다립니다 |
| Swift | 5.10 이상. 저희는 6.4를 썼습니다 | 사람이 Xcode나 Command Line Tools를 올립니다 |
| `git` | 버전 번호 | Command Line Tools에 들어 있습니다 |

`build.sh`는 `/Applications/Xcode.app`이 있으면 그것을 쓰고, 없으면 Command Line Tools를 씁니다.

두 폴더에서 이미 설치한 앱을 찾습니다.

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

- 아무것도 나오지 않으면 이 두 폴더에 설치된 앱이 없습니다.
- Viewer의 번들 ID는 `cloud.bareum.remote`입니다. 이 ID인 `Bareum Remote.app`은 옛 이름을 쓰던 Viewer 1.1.0입니다.
  앱의 경로와 버전을 사람에게 보여 주고 업데이트해도 되는지 확인합니다. 5단계에서는 그 앱이 있는 폴더를 씁니다.
- `cloud.bareum.remote-host`는 조작받는 쪽의 앱입니다. 그대로 둡니다.

## 2. 소스 받기

폴더 하나를 정해 업데이트할 때도 쓰십시오.

```sh
git clone https://github.com/bareum-cloud/remote-viewer.git "$HOME/bareum-build/remote-viewer"
cd "$HOME/bareum-build/remote-viewer"
```

누군가 검토한 소스를 그대로 빌드하려면 받은 커밋 해시 전체를 씁니다. 내려받는 파일과 같은 소스는 그 Release의 태그(예: `v1.4.0`)입니다.

```sh
git checkout --detach <커밋>
```

어느 쪽이든 무엇을 빌드하는지 적어 둡니다.

```sh
git rev-parse HEAD
```

## 3. 빌드하기

```sh
./build.sh
```

마지막 줄에 `만들었습니다: …/build/Bareum Remote Viewer.app (서명: -)`이 나옵니다. `-`는 임시 서명이라는 뜻입니다. 설치는 하지 않습니다.
앞서 빌드한 앱은 `build/previous/`에 남습니다.

## 4. 서명

위 명령은 인증서 없이 **임시 서명**을 합니다. 쓰는 데는 충분합니다. 다만 macOS는 임시 서명한 앱을 내용의 해시로 알아보므로, **바뀐 소스로
빌드하면 다른 앱으로 봅니다. 업데이트한 뒤에는 사람이 권한을 다시 허용해야 합니다.** 같은 소스를 같은 폴더에서 다시 빌드했을 때는
해시가 같았고, 다른 폴더에서는 달랐습니다.

코드 서명 인증서가 있으면 그럴 필요가 없습니다. 이 Mac에 있는지 봅니다.

```sh
security find-identity -v -p codesigning
```

나오면 써도 되는지 사람에게 묻고 그 이름으로 빌드합니다.

```sh
./build.sh "인증서 이름"
```

macOS가 키를 써도 되는지 물을 수 있습니다. 사람이 답합니다. `0 valid identities found`이면 인증서가 없는 것이니 임시 서명한 앱으로
계속합니다. 이 저장소에는 인증서를 만드는 스크립트가 없습니다. `scripts/ensure-signing.sh`는 Apple Developer ID를 찾기만 하며 배포본을
만들 때 씁니다. 스스로 인증서를 만들거나 키체인을 바꾸지 마십시오.

결과를 확인합니다.

```sh
codesign --verify --deep --strict "build/Bareum Remote Viewer.app" && echo "signature ok"
```

## 5. 설치하기

옛 Viewer가 있으면 사람이 그 창에서 `⌘Q`를 누르거나 Dock 아이콘에서 종료합니다. 1단계에서 찾은 폴더를 씁니다.
처음 설치하고 관리자 계정이면 `/Applications`, 관리자 계정이 아니면 `$HOME/Applications`를 씁니다.

선택한 폴더가 `$HOME/Applications`이면 아래 첫 줄을 `applications_dir="$HOME/Applications"`로 바꿉니다. 이후 단계에서도 같은 값을 씁니다.

```sh
applications_dir="/Applications"
bash scripts/install-viewer.sh "build/Bareum Remote Viewer.app" "$applications_dir"
```

스크립트는 같은 볼륨의 새 폴더에 앱을 복사하고 서명을 확인한 뒤 기존 앱을 교체합니다. Viewer 1.1.0의 경우 새 앱을 먼저 놓고 나서
옛 이름의 앱을 따로 보관합니다. `Previous app:` 뒤의 전체 경로는 되돌릴 때 필요하니 적어 둡니다. 이전 앱은 앱 옆의
`.bareum-viewer-install.…`으로 시작하는 숨은 폴더에 남습니다.

## 6. 확인하기

```sh
installed_app="$applications_dir/Bareum Remote Viewer.app"
plutil -extract CFBundleShortVersionString raw "$installed_app/Contents/Info.plist"
codesign --verify --deep --strict "$installed_app" && echo "signature ok"
open "$installed_app"
sleep 3; pgrep -fl "Bareum Remote Viewer.app/Contents/MacOS/BareumRemote"
```

`1.4.0` 이상, `signature ok`, 실행 중인 앱 한 줄이 나와야 합니다.

## 7. 사람만 할 수 있는 것

1. macOS가 **로컬 네트워크**를 물으면 **허용**을 누릅니다. 같은 네트워크의 컴퓨터에 연결할 때 필요합니다.
2. **시스템 설정 → 개인정보 보호 및 보안 → 손쉬운 사용**에서 **Bareum Remote Viewer**를 켭니다. macOS 27에서는
   **시스템 및 앱 보호 기능 오버라이드**입니다. 처음 연결할 때 앱이 물으며, 그 화면을 여는 단추가 있습니다.
3. 조작할 Mac의 Bareum Remote에서 **링크 복사**를 누릅니다. Viewer 위쪽 칸에 주소를 붙여 넣고 **연결**을 누릅니다. Bareum Remote의 Tailscale
   주소는 `:7453`으로 끝납니다.
4. 접속 코드를 물으면 넣습니다. 코드는 Bareum Remote의 **접속 코드** 카드에 있습니다.

상대 Mac이 보이고 그쪽에서 `⌘Tab`이 동작하면 설치가 끝난 것입니다.

## 업데이트

먼저 사람이 앱에서 연결을 끊고 메뉴 막대의 **연결 → 서버와 접속 코드 백업…**으로 백업해 둡니다(1.4.0부터). 암호는 사람이 정하고, AI 도구는
암호를 묻거나 백업 파일을 열지 않습니다.

같은 소스 폴더에서 실행합니다.

```sh
git switch main
git pull --ff-only
```

3단계부터 6단계까지 다시 합니다. 커밋을 고정하려면 대신 `git fetch`와 `git checkout --detach <커밋>`을 씁니다. 임시 서명이면 권한을 다시
허용합니다. 스위치가 켜져 있는데 동작하지 않으면 사람이 목록에서 앱을 **−**로 지우고 다시 넣습니다.

임시 서명한 앱을 새로 빌드하면 저장한 접속 코드를 읽지 못할 수 있습니다. macOS가 키체인 접근을 물으면 사람이 답합니다. 앱이 키체인
오류를 보이면 접속 코드를 다시 넣어야 할 수 있습니다.

## 되돌리기

사람이 앱을 종료합니다. 새 셸이라면 `applications_dir`를 5단계에서 쓴 폴더로 정합니다. `Previous app:` 뒤에 나온 전체 경로를 씁니다.
이전 앱 이름까지 그대로 넣습니다.

```sh
bash scripts/install-viewer.sh "<이전 앱 위치>" "$applications_dir"
```

1.4.0에서 끝나지 않은 복원이 있으면 이전 버전으로 바꾸기 전에 1.4.0을 한 번 열어 되돌리기를 마칩니다. 이전 버전은 백업 파일을 열지 못합니다.

1.1.0으로 돌아가려면 서버 목록을 먼저 바꿉니다. [README의 설치](README.ko.md#설치)를 보십시오.

## 지우기

사람이 앱을 종료하고 휴지통에 넣습니다. 그 뒤에 `⌘Tab`이 동작하지 않으면 앱이 강제 종료된 것입니다. 앱을 한 번 켰다가 끝냅니다.

다음은 남습니다. 필요 없으면 사람이 지웁니다.

- `~/Library/Application Support/BareumRemote/`: 서버 목록과 기록
- 저장한 액세스 키. 앱을 지우기 전에 앱에서 서버를 지우면 키와 로그인 쿠키도 지워집니다
- 직접 만든 `.bareumbackup` 백업 파일
- `~/bareum-build/`: 소스
- 설치한 앱 옆의 `.bareum-viewer-install.…` 폴더에 보관한 이전 앱
- 개인정보 보호 및 보안의 항목

## 흔한 오류

| 문구 | 할 일 |
|---|---|
| `invalid active developer path` | Command Line Tools가 없습니다. 1단계를 봅니다 |
| `package … is using Swift tools version 5.10.0 but the installed version is …` | Swift가 낮습니다. 1단계를 봅니다 |
| `You have not agreed to the Xcode license` | 사람이 Xcode를 한 번 열고 동의합니다 |
| `/Applications`에 `Permission denied` | `~/Applications`를 씁니다. `sudo`를 쓰지 않습니다 |
| 권한을 켰는데 앱이 계속 물음 | 목록에서 앱을 **−**로 지우고 다시 넣은 뒤 앱을 다시 엽니다 |
| 상대 Mac이 응답하지 않음 | 그쪽에 Bareum Remote가 켜져 있는지, 주소에 포트가 있는지, 두 Mac이 같은 네트워크나 Tailscale 네트워크에 있는지 봅니다 |
| macOS가 앱을 열 수 없다고 함 | 이 Mac에서 빌드한 앱에서는 나오지 않아야 합니다. 멈추고 묻습니다. 내려받은 앱이면 [README](README.ko.md#내려받아-설치하기)의 절차대로 사람이 직접 엽니다 |
