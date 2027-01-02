# Bareum Remote Viewer

[English](README.md)

[Bareum Remote](https://github.com/bareum-cloud/remote)가 실행 중인 Mac에 연결하는 macOS 앱입니다. 원격 화면이 앞에 있는
동안 **모든 키**를 그 컴퓨터로 보냅니다. `⌘Tab` · `⌘Space` · `⌘Q` 같은 시스템 단축키도 내 Mac 이 아니라 원격
컴퓨터에서 동작합니다. **TailRemote** 와 **CokacRemote** 호스트에도 연결할 수 있습니다.

화면 · 소리 · 클립보드 · 파일 전송 · 설정은 호스트가 주는 웹 화면을 앱 창 안에 그대로 보여 줍니다. 이 앱은 보는
쪽입니다. 조작할 컴퓨터에는 호스트 프로그램을 따로 설치해야 합니다.

| 상대 컴퓨터가 있는 곳 | 연결할 수 있나 |
|---|---|
| 같은 공유기(LAN) | 됩니다. 호스트의 LAN / VPN 주소를 씁니다 |
| 같은 VPN | 됩니다. 호스트의 LAN / VPN 주소를 씁니다 |
| 같은 Tailscale 네트워크(장소와 관계없음) | 됩니다. 호스트의 Tailscale 주소를 씁니다 |
| VPN 도 Tailscale 도 없는 그 밖의 인터넷 | **안 됩니다.** 중계 서버가 없습니다. 대신 호스트의 포트를 인터넷에 열지 마세요 |

[kstost/cokactail-viewer](https://github.com/kstost/cokactail-viewer)를 고친 것이고 라이선스도 같습니다(AGPL-3.0).
자세한 내용은 [cokactail-viewer에서 고친 것](#cokactail-viewer에서-고친-것)에 있습니다.

## 만든 이유

저희는 원래 kstost 님의 cokactail-viewer를 쓰고 있었습니다. 원격 Mac에서 한글을 입력할 때도 Mac의 기본 한/영 전환 키인 Caps Lock을 그대로 쓰고 싶어서 이 뷰어를 고쳐 만들었습니다. Caps Lock을 짧게 누르면 원격 Mac의 한/영이 바뀌고, 길게 누르면 대문자가 고정됩니다.

접속할 컴퓨터를 관리하는 서버 목록도 추가했습니다.

- 앱을 열면 서버 목록이 먼저 보입니다. 서버를 추가, 수정, 삭제하고 자주 쓰는 서버는 고정할 수 있습니다.
- 최근 접속한 서버와 각 서버가 켜져 있는지 보여 줍니다.
- 앱을 끝내지 않고 연결을 끊어 목록으로 돌아올 수 있습니다.
- 서버 목록과 접속 코드를 파일로 백업하고 다른 Mac에서 복원할 수 있습니다.

보안도 강화했습니다.

- 접속 코드를 주소와 나누어 이 Mac의 키체인에 저장합니다. 서버 목록 파일에는 코드가 남지 않습니다.
- 백업 파일은 암호로 잠급니다.
- 앱을 켜도 저절로 연결하지 않습니다. 다른 앱에서 연 연결은 원격 화면을 한 번 눌러야 입력이 시작됩니다.

## 내려받아 설치하기

[Releases](https://github.com/bareum-cloud/remote-viewer/releases/latest)에서 `Bareum-Remote-Viewer-<버전>-macos-arm64.dmg`를 받습니다. Apple Silicon Mac과
macOS 13 이상에서 씁니다.

> [!IMPORTANT]
> 저희는 아직 Apple 개발자로 등록하지 않았습니다. 앱은 임시 서명만 되어 있고 Apple의 공증을 받지 않았습니다. 그래서 처음 열 때
> 확인되지 않은 개발자 경고가 나옵니다. 이 경고를 직접 해제하고 쓸 분만 쓰십시오. 파일은 이 저장소에 공개된 태그의 코드를 GitHub Actions에서
> 그대로 빌드한 것입니다. 불안하면 [직접 빌드](INSTALL.ko.md)해서 쓰십시오.

1. 받은 파일이 Release의 `SHA256SUMS.txt`와 같은지 확인합니다. 1.4.0 파일의 예입니다.

   ```sh
   shasum -a 256 ~/Downloads/Bareum-Remote-Viewer-1.4.0-macos-arm64.dmg
   ```
2. DMG를 열고 **Bareum Remote Viewer**를 **Applications**로 끌어다 놓습니다.
3. 앱을 한 번 엽니다. 경고가 나오면 **완료**를 누릅니다. **휴지통으로 이동**을 누르지 마십시오. 단추 이름은 macOS 버전에 따라 다를 수 있습니다.
4. **시스템 설정 → 개인정보 보호 및 보안**을 열고 아래로 내려 **그래도 열기**를 누릅니다. 이 단추는 앱을 열어 본 뒤 약 1시간 동안 보입니다. macOS가 로그인 암호를 물으면 입력합니다.
5. 경고가 다시 나오면 **열기**를 누릅니다. 그 뒤에는 평소처럼 열립니다.

Apple의 안내는 [알 수 없는 개발자의 Mac 앱 열기](https://support.apple.com/ko-kr/guide/mac-help/mh40616/mac)에 있습니다. Gatekeeper를 통째로 끄지 마십시오.

**업데이트.** 먼저 메뉴 막대의 **연결 → 서버와 접속 코드 백업…**으로 백업하고 앱을 종료한 뒤 새 DMG의 앱으로 바꿉니다. 임시 서명이라 macOS가 새
버전을 다른 앱으로 봅니다. 위 경고를 다시 해제하고 손쉬운 사용 권한도 다시 허용해야 합니다. 키체인에 저장한 접속 코드를 읽지 못해 다시 넣어야 할
수도 있습니다.

Windows용 Viewer는 없습니다. Windows에서는 웹 브라우저로 Bareum Remote에 접속합니다.

## 설치

소스에서 직접 빌드하는 방법입니다.

**AI 코딩 도구를 쓴다면** 접속하는 쪽 Mac에서 아래 문장을 붙여 넣으세요.

```text
https://github.com/bareum-cloud/remote-viewer/blob/main/INSTALL.ko.md 를 읽고 이 Mac에 Bareum Remote Viewer를 빌드해서 설치해 줘.
```

Bareum Remote Viewer는 접속하는 쪽 Mac에, [Bareum Remote](https://github.com/bareum-cloud/remote)는 조작할 Mac에 설치합니다.

**직접 한다면** [INSTALL.ko.md](INSTALL.ko.md)를 따르세요. 확인 방법, 서명, 되돌리기, 흔한 오류가 있습니다. 앱은 macOS 13 이상에서
실행되고, 빌드하려면 macOS 14 이상과 Swift 5.10 이상이 든 Xcode 또는 Xcode Command Line Tools가 필요합니다. 줄이면 다음과 같습니다.

```sh
git clone https://github.com/bareum-cloud/remote-viewer.git
cd remote-viewer
./build.sh
```

`build/Bareum Remote Viewer.app`이 만들어집니다. 응용 프로그램 폴더에 넣으세요.

**1.1.0에서 업그레이드할 때.** 이 뷰어의 1.1.0은 이름이 `Bareum Remote.app`이었고, 지금은 조작받는 쪽 앱이 그 이름을 씁니다.
앞 뷰어를 종료하고 응용 프로그램 폴더 밖으로 옮긴 뒤 새 앱을 넣으세요. 1.1.0으로 돌아가려면
두 앱을 모두 종료하고 저장소에서 아래 명령을 실행한 뒤 앞 앱을 엽니다. 현재 목록은
`servers.1.2-*.json`으로 보관하고 사용 중인 목록의 `auto`를 `control-option-space`로 바꿉니다.

```sh
swift scripts/rollback-list.swift "${HOME}/Library/Application Support/BareumRemote/servers.json"
```

앱은 Mac의 언어 설정에 따라 한국어 또는 영어로 표시됩니다.

임시 서명으로 만들기 때문에 업데이트하면 macOS 가 다른 앱으로 봅니다. 그때는 손쉬운 사용 권한을
껐다가 다시 켜 주세요. 가지고 있는 인증서로 서명하면 그럴 필요가 없습니다: `./build.sh "인증서 이름"`

## 처음 연결하기

1. **조작할 컴퓨터에 호스트를 설치합니다.** Mac 이면 [Bareum Remote](https://github.com/bareum-cloud/remote)를 설치하고 열어
   「링크 복사」를 누릅니다. [TailRemote](https://github.com/LewisOrton/tailremote#quick-start)(Windows · Linux 도 지원)나
   [CokacRemote](https://github.com/kstost/cokactail#download)도 쓸 수 있습니다. 그때는 호스트 창에 보이는 주소를
   복사합니다. Tailscale 주소를 쓰려면 두 컴퓨터가 같은 Tailscale 네트워크에 연결되어 있어야 하며, 그 네트워크의
   [HTTPS 인증서를 켜야 합니다](https://tailscale.com/docs/how-to/set-up-https-certificates). CokacRemote 는 Tailscale 주소만 씁니다.
2. Bareum Remote Viewer 위쪽 칸에 **그 주소를 붙여 넣고 「연결」을 누릅니다.** 주소에 접속 코드가 들어 있으면(`/t/코드` 또는 `?token=`) 앱이 코드를
   대신 전송합니다. 목록에 저장하려면 「서버 추가…」로 넣은 뒤 두 번 누릅니다. 「서버 추가」 또는 「서버 수정」의 **액세스 키** 칸에
   코드나 링크를 붙여 넣으면 코드만 따로 저장합니다. 다른 주소의 링크도 받을 수 있으니 표시된 출처를 확인하세요.
   「보기」로 코드를 확인하고 「지우기」를 누른 뒤 저장하면 키를 삭제합니다.
3. 앱이 물으면 **손쉬운 사용 권한을 켭니다.** 켜면 저절로 이어서 연결합니다.
4. **호스트가 물으면 로그인합니다.** 넣을 것은 호스트마다 다릅니다.

| 호스트 | 묻는 것 | 어디서 찾나 |
|---|---|---|
| **Bareum Remote** 의 두 주소 모두 | 접속 코드. Tailscale 쪽은 그 Mac 에서 끌 수 있습니다 | Bareum Remote 창의 「접속 코드」 카드. LAN / VPN 링크에는 코드가 이미 들어 있습니다 |
| TailRemote 의 **LAN / VPN** 주소 | 접속 코드 | 조작할 컴퓨터의 TailRemote 창에 보이는 주소에서 `/t/` 뒤의 6자입니다 |
| TailRemote 의 **Tailscale** 주소 | 묻지 않습니다. 누가 연결할 수 있는지는 Tailscale 네트워크가 정합니다 | – |
| CokacRemote | 원격 암호 | 그 컴퓨터의 CokacRemote 창이나 `cokacremote password` 명령으로 정한 암호 |

여섯 칸 로그인(Bareum Remote 1.3.0, TailRemote 2.5.1)과 이전 한 칸 로그인을 지원합니다. 로그인 화면의 머리에는 호스트 프로그램의 이름 대신
서버 이름이 나옵니다.

**접속 코드는 한 번만 넣으면 됩니다.** 목록에 있는 서버에서 코드가 통하면 키체인에 저장하고, 다음부터 앱이 대신 보냅니다. 직접 넣은 코드와
위쪽 주소 칸에 넣은 링크의 코드가 모두 해당합니다. 저장된 코드와 다른 코드가 통했을 때는 대개 바꿀지 먼저 묻습니다.
저장하고 싶지 않으면 목록에 추가하지 말고 주소로 연결하세요. 저장한 코드는 「서버 수정」의 액세스 키에서 지웁니다.

- 저장한 코드는 서버와 주소(스킴·호스트·포트)가 일치할 때만 보내며 입력칸에 표시하지 않습니다. 새 링크를 넣으면 그 코드가 우선합니다.
- 저장한 코드가 거절되면 수정 창이 열리고 자동 전송을 멈춥니다. 같은 코드로 직접 로그인하거나 코드를 바꾸면 다시 시작합니다.
- 결과를 확인하지 못했으면 60초가 지난 뒤 새로 연결할 때 한 번 더 보냅니다. 또 확인하지 못하면 직접 넣어야 합니다.
- 호스트는 잠깐 사이에 여러 번 틀리면 맞는 코드도 막습니다. 그래서 최근에 실패가 이어졌으면 앱이 기다렸다가 보냅니다. 기다리는 동안에도 직접 넣을 수 있습니다.

### 백업과 복원

서버 목록과 접속 코드를 암호로 잠근 파일 하나에 담아 두었다가 이 Mac이나 다른 Mac에서 되살릴 수 있습니다. 연결을 끊은 상태에서
메뉴 막대의 **연결**을 여세요.

- **서버와 접속 코드 백업…**: 10자 이상의 암호를 정하고 저장할 자리를 고릅니다. 코드가 저장되지 않은 서버는 이름을 알려 줍니다.
- **백업에서 복원…**: 파일을 고르고 암호를 넣으면 바뀔 것을 먼저 보여 줍니다. 없는 서버를 추가하고, 있는 서버의 없거나 틀린 코드를 채웁니다.
  코드가 서로 다른 서버는 체크했을 때만 바꿉니다. 백업에 없는 서버는 지우지 않습니다.

**파일과 암호가 있으면 누구나 그 컴퓨터들에 접속할 수 있습니다.** 암호를 잊으면 파일을 열 수 없습니다. 파일이 새어 나갔다면 조작할 컴퓨터마다
접속 코드를 새로 만드세요. 호스트가 거절한 코드, 로그인 쿠키, 최근 접속은 담지 않습니다.

옛 TailRemote 주소의 접속 코드는 32자입니다. 주소에 `?token=` 이 있으면 그 뒤의 코드 전체를 넣습니다.

Bareum Remote 와 TailRemote 의 로그인 칸에 LAN / VPN 주소를 통째로 붙여 넣을 수 있습니다. 스킴, 호스트, 포트가 지금 연결한 주소와 같고
접속 코드가 하나만 있으면 바로 제출합니다. 그 밖에는 입력칸 내용을 그대로 두고 알립니다.

**Bareum Remote 에서 열기.** 이 Mac 에도 Bareum Remote 가 있으면 「다른 기기」 탭에서 고른 기기를 이 앱으로 열 수 있습니다.
Tailscale 이름과 포트 7453 · 7443 으로 된 주소만 받습니다. 목록에 없는 주소를 열거나 지금 연결을 바꿔야 하면 먼저 묻습니다.
원격 화면을 한 번 눌러야 키 입력이 시작됩니다.

### 주소

| 적은 것 | 여는 곳 |
|---|---|
| `my-mac.example.ts.net:7453` | `https` · Bareum Remote |
| `my-mac.example.ts.net:7443` | `https` · TailRemote |
| `my-mac.example.ts.net` | `https` · 포트 7443. **Bareum Remote 라면 `:7453` 을 붙이세요** |
| `192.0.2.10:7454` | `http` · Bareum Remote LAN |
| `192.0.2.10:7444` | `http`(TailRemote 의 LAN / VPN 방식) |
| `https://my-mac.example.ts.net` | 적은 대로(포트 443) |
| `http://192.0.2.10:7444/t/코드` | 주소만 엽니다. 코드는 로그인 칸에 한 번 대신 넣습니다 |

LAN / VPN 방식은 암호화하지 않는 `http` 를 씁니다. 로그인 내용이 암호화되지 않으므로 믿을 수 있는 네트워크나
VPN 안에서만 쓰세요.

앱이 실행 중인 Mac 자신에게는 연결하지 않습니다. 누른 키가 끝없이 되돌아오기 때문입니다.

### 원격 화면에서

- 키가 모두 원격으로 가므로 이 앱의 도구 막대와 메뉴는 **마우스로** 누릅니다. 전체 화면에서는 위쪽 끝으로 마우스를 옮기세요.
- 도구 막대의 **「연결 끊기」**를 누르면 서버 목록으로 돌아갑니다.
- **`⌃⌥⇧⌘⎋`**(Control + Option + Shift + Command + Esc)는 키보드를 내 Mac 에 돌려주고 앱을 숨깁니다.
- 연결 화면에 **「연결이 시작되지 않았습니다」**가 나오면 로컬 네트워크 허용 창에서 허용하거나
  **시스템 설정 → 개인정보 보호 및 보안 → 로컬 네트워크**에서 권한을 확인하세요. 그런 다음 도구 막대의 **「새로고침」**을 누르세요.
- 연결된 뒤 영상이 멈추면 **「보기 → 영상 다시 표시」**를 누르세요.
- **Caps Lock**을 짧게 누르면 원격 컴퓨터의 한/영을 바꿉니다. 보낼 키는 서버마다 고릅니다. Mac 기본값인 **Caps Lock**은 호스트의 지원 표시가 없으면
  Control + Option + Space를 보냅니다. **Caps Lock 신호 그대로**는 Caps Lock 키를 보냅니다.
  Windows 기본값은 한/영 키(Lang1)입니다.
- 원격 입력이 가능해지면 현재 연결의 로그인 정보로 `/api/status`를 조회합니다. 조회에 실패하면 다음에 Caps Lock을 누를 때 다시 확인합니다.
  Mac으로 확인된 뒤 **Caps Lock**을 0.5초 이상 길게 눌렀다 떼면 **대문자 고정 켜짐**이 뜹니다.
  다시 짧게 누르거나 가로채기가 풀리면 꺼집니다. Windows와 확인 전에는 짧은 누름만 동작합니다.
- Caps Lock을 떼기 전에 영문 글자 키를 누르면 0.5초 미만에는 한/영을 바꾸거나 고정을 풀고, 0.5초부터는 기존 고정 상태로 글자를 보냅니다.
  고정 중 `⌘` · `⌃` · `⌥` 없이 누른 글자에는 Caps 상태를 보내며, 글자를 뗄 때도 누를 때 보낸 값을 씁니다.
- 이 Mac의 Caps 상태는 가로채기를 시작할 때의 값으로 되돌립니다. 마지막 복원은 가로채기가 풀리는 순간에 합니다.
  Caps Lock을 누른 채 다른 앱으로 전환하면 이후 macOS가 Caps Lock을 켤 수 있습니다. 상태를 읽을 수 없으면 복원과 대문자 고정을 쓸 수 없지만
  짧은 누름과 다른 키는 계속 동작합니다. 복원 전에 앱을 강제 종료하면 바뀐 상태가 남을 수 있습니다.
  그때는 이 Mac에서 Caps Lock을 직접 원래대로 돌려 주세요. ABC 전환을 켜 두면 이 Mac의 입력 소스도 함께 바뀔 수 있습니다.

서버 목록에서는 `↑` `↓` 로 고르고, `Return` 으로 연결하고, `Delete` 로 지웁니다. `⌘N` 은 추가, `⌘E` 는 수정, `⌘P` 는 고정입니다.

앱이 앞에 있고 서버 목록이 보이면 등록한 주소와 최근 주소의 `/api/status`를 15초마다 조회합니다.
쿠키를 보내지 않으며, 사용자가 평문 HTTP로 적은 주소도 조회합니다.

## 권한

| 권한 | 왜 필요한가 |
|---|---|
| **손쉬운 사용** | `⌘Tab` 같은 단축키는 앱보다 macOS 가 먼저 처리합니다. 이 권한이 있는 앱만 그보다 먼저 받을 수 있습니다. 권한이 없으면 서버 목록은 쓸 수 있지만 연결하지 않습니다. macOS 27 에서는 화면 이름이 **시스템 및 앱 보호 기능 오버라이드**입니다 |
| **로컬 네트워크** | 앱을 켠 뒤 처음 서버 목록이 보일 때 권한을 요청합니다. macOS 15 이상에서 허용 창이 뜨면 같은 네트워크에 있는 컴퓨터에 연결할 수 있게 허용하세요. 시스템 설정 → 개인정보 보호 및 보안 → 로컬 네트워크에서 권한을 바꿀 수 있습니다 |

둘 다 시스템 설정 → 개인정보 보호 및 보안에 있습니다.

## 키를 다루는 법

다음이 모두 맞을 때만 키보드를 가로챕니다. 앱이 맨 앞에 있고, 앱의 창이 키보드를 받고 있고, 원격 화면이 보이고,
앱의 대화 상자가 떠 있지 않을 때입니다. 서버 목록 · 로그인 칸 · 다른 앱에서는 평소처럼 내 Mac 이 키를 받습니다.

- **비공개 API.** 가로채는 동안 Apple 이 문서로 공개하지 않은 함수 `CGSSetSymbolicHotKeyEnabled` 로 macOS 시스템
  단축키를 끄고, 멈추면 바로 다시 켭니다. macOS 업데이트로 동작하지 않게 될 수 있고, 이 함수를 쓰는 앱은 Mac App
  Store 에 올릴 수 없습니다.
- **앱이 비정상 종료되면** 그 순간 단축키를 되돌립니다. 강제 종료되었다면 다음에 켤 때 되돌립니다. `⌘Tab` 이 동작하지
  않으면 앱을 한 번 켰다가 끝내세요.
- **보안 입력.** 암호 관리자 같은 다른 앱이 macOS 의 보안 입력을 켜 두면 또 다른 앱의 전역 단축키가 먼저 동작할 수
  있습니다. 그동안 창 제목 아래에 경고가 보입니다.
- **가로챌 수 없는 것.** 전원 버튼 · Touch ID · Caps Lock 불빛입니다. 밝기처럼 호스트가 모르는 키는 버립니다.

**클립보드.** 호스트의 웹 화면이 두 컴퓨터의 클립보드를 맞춥니다. 내 Mac 의 클립보드 글은 원격 화면이 앞에 있을 때만
읽을 수 있습니다. 내 Mac 의 클립보드에 쓰는 것은 연결되어 있는 동안 앱이 뒤에 있어도 됩니다.

## 자료 위치

| 자리 | 내용 |
|---|---|
| `~/Library/Application Support/BareumRemote/servers.json` | 서버 이름과 주소, 최근 접속 주소 |
| `~/Library/Application Support/BareumRemote/access-limits.json` | 최근에 코드를 보낸 주소와 시각. 코드는 없습니다 |
| `~/Library/Application Support/BareumRemote/log.txt` · `log.previous.txt` | 진단 기록. 하나에 약 5 MiB 까지 |
| `~/Library/WebKit` 와 `~/Library/Caches` 의 `cloud.bareum.remote` · `~/Library/HTTPStorages/cloud.bareum.remote.binarycookies` | 호스트 웹 화면의 자료. 로그인 쿠키가 들어 있습니다 |
| `~/Library/Preferences/cloud.bareum.remote.plist` | 창 위치, 되돌릴 시스템 단축키 |
| `~/Downloads` | 호스트에서 받은 파일 |

- 앱은 저희를 포함해 누구에게도 정보를 보내지 않습니다. 사용 통계도 업데이트 확인도 없습니다.
- 저장한 액세스 키와 거절 여부, 결과를 기다리는 요청 번호와 보낸 시각은 이 Mac의 파일 기반 로그인 키체인에 보관합니다. 자체 서명 빌드에는
  데이터 보호 키체인의 앱 접근 그룹이 없어 생성한 앱만 기본으로 허용하는 접근 목록을 씁니다. 키체인이 잠겨 있으면 잠금 해제가 필요합니다.
  접속 코드는 서버 목록이나 그 사본, 앱 기록에 적지 않습니다. 사용자가 만든 백업 파일에는 암호화해 담습니다(PBKDF2-HMAC-SHA256 60만 번, AES-256-GCM).
- 코드를 저장하지 않아도 호스트의 로그인 쿠키는 이 Mac에 남습니다. TailRemote의 `tr_direct` 쿠키에는 코드가 그대로 들어 있으며
  최대 1년간 남습니다. Bareum Remote의 쿠키에는 코드로 계산한 값이 들어 있으며 최대 30일간 남습니다.
  키나 서버를 지우거나 주소를 바꾸면 기존 호스트와 연결을 끊고 해당 쿠키를 지웁니다. 같은 호스트의 다른 포트도 로그아웃됩니다.
- 기록에 클립보드 글과 평범하게 친 글자는 없습니다. **호스트 이름 · 누른 단축키 · 앱의 경로**는 있으니 남에게 보내기
  전에 가려 주세요.

`servers.json` 은 손으로 만들어도 됩니다. `name` 과 `address` 만 있으면 됩니다.

```json
{"servers": [
  {"name": "작업실", "address": "https://my-mac.example.ts.net:7453/", "pinned": true},
  {"name": "노트북", "address": "my-pc.example.ts.net", "kind": "windows", "languageKey": "lang1"}
]}
```

`kind` 는 `mac` · `windows`, `languageKey` 는 `auto` · `control-option-space` · `control-space` · `lang1` · `caps-lock` 입니다.

## cokactail-viewer에서 고친 것

이 앱은 Seungtae Kim([kstost](https://github.com/kstost)) 님의
[kstost/cokactail-viewer](https://github.com/kstost/cokactail-viewer)를 커밋
[`2adb4be`](https://github.com/kstost/cokactail-viewer/commit/2adb4be)(버전 1.0.10)에서 이어받은 것입니다. cokactail-viewer의 커밋
이력을 이 저장소에 그대로 두었습니다. 원저작자가 이 수정본을 보증하거나 지원하지 않습니다.

바름클라우드(Bareum Cloud)가 **2026년 12월 23일**부터 고치고 있습니다. 1.4.0까지 크게 바뀐 것은 다음과 같습니다.

- 서버 목록이 시작 화면입니다. 고정한 서버와 최근 접속이 보이고, 켤 때 저절로 연결하지 않습니다.
- 앱을 끝내지 않고 연결을 끊어 목록으로 돌아갈 수 있습니다. 연결마다 웹 화면을 새로 만듭니다.
- 한/영 전환에 쓸 키는 서버마다 정합니다.
- 주소에 든 접속 코드를 주소와 나누고, 주소와 함께 저장하지 않습니다. 목록에 있는 서버에서 통한 코드는 키체인에 따로 저장합니다.
- 서버 목록과 접속 코드를 암호로 잠근 파일로 백업하고 복원합니다.
- 여섯 칸 로그인과 이전 한 칸 로그인을 지원하고, 로그인 화면에 서버 이름을 보입니다.
- 서버 목록에 각 서버가 켜져 있는지 표시합니다.
- 원격 Mac에서 Caps Lock을 길게 누르면 대문자를 고정합니다.
- Bareum Remote의 포트를 알아보고, Bareum Remote에서 고른 기기를 이 앱으로 엽니다.
- 앱이 실행 중인 Mac 자신에게는 연결하지 않습니다.
- 영상과 입력 채널이 모두 준비되었을 때만 키를 보냅니다.
- 웹 화면의 전체 화면을 끄고 창 전체 화면만 씁니다.
- 앱은 한 번에 하나만 실행됩니다.
- 앱 이름 · 아이콘 · 식별자 · 자료 폴더를 cokactail-viewer와 나누었습니다.

전체 목록은 [CHANGELOG.ko.md](CHANGELOG.ko.md)([영어](CHANGELOG.md)), 정확한 출처와 커밋, 고친 파일은 [ORIGIN.ko.md](ORIGIN.ko.md), 저작권 표시는 [NOTICE](NOTICE)에 있습니다.

## 이름

Bareum Remote Viewer 와 [Bareum Remote](https://github.com/bareum-cloud/remote)는 바름클라우드가 만듭니다. **TailRemote · CokacRemote · Tailscale 과 관계가 없으며, 그쪽의 보증이나
지원을 받지 않습니다.** 이 이름들은 각 소유자의 것이고, 무엇과 함께 쓸 수 있는지 설명하려고만 적었습니다. 자세한
내용은 [TRADEMARKS.md](TRADEMARKS.md)에 있습니다.

## 참여와 보안

빌드와 시험 방법은 [CONTRIBUTING.md](CONTRIBUTING.md)에 있습니다. 보안 문제는 [SECURITY.md](SECURITY.md)에 적은 대로
비공개로 알려 주세요.

## 라이선스

cokactail-viewer와 같은 [GNU Affero General Public License v3.0](LICENSE)입니다. 빌드한 앱의 `Contents/Resources/` 에
`LICENSE` 와 `NOTICE` 가 함께 들어갑니다.

### cokactail-viewer의 무보증 고지

> CokacRemote Viewer is provided free of charge, "AS IS", without warranty of any kind, either express or implied. The software may contain bugs, errors, security vulnerabilities, or other defects and is not guaranteed to operate correctly, reliably, or securely under all circumstances.
>
> **Use this software entirely at your own risk.**
>
> To the maximum extent permitted by applicable law, the developers and contributors shall not be held liable for any damages or losses arising from the use of or inability to use this software, including but not limited to data loss, data corruption, privacy breaches, unauthorized access, unintended remote actions, system failures, financial losses, business interruptions, or any other direct, indirect, incidental, or consequential damages.
>
> Users are responsible for maintaining appropriate backups, implementing adequate security measures, and ensuring that the software is suitable for their intended use.
