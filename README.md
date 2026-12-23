# Bareum Remote

**CokacRemote** 나 **TailRemote** 호스트가 도는 컴퓨터에 붙는 macOS 앱이다. 원격 화면이 앞에 있는 동안
`⌘Tab` · `⌘Space` · `⌘Q` 같은 시스템 단축키까지 모든 키를 원격 컴퓨터로 보낸다.
화면 · 소리 · 클립보드 · 파일 전송 · 설정은 호스트가 주는 웹 화면 그대로다.

## 원본과 저작자

이 저장소는 [kstost/cokactail-viewer](https://github.com/kstost/cokactail-viewer) 1.0.9(커밋 `23a69c8`)를
고친 것이다. 원본의 저작권은 원저작자에게 있고, 원본의 커밋 이력을 그대로 이어 둔다.
원본과 이 사본 모두 [GNU Affero General Public License v3.0](LICENSE)이다. 앱 묶음에도 LICENSE 를 넣는다.
원본 저작자가 이 사본을 보증하거나 지원하지 않는다.

## 고친 것 (2026-12-23)

- **서버 목록이 시작 화면이다.** 주소 칸, 「내 서버」(이름 · 고정 · 고치기 · 지우기), 「최근 접속」. 켤 때 저절로 연결하지 않는다
- **연결을 끊을 수 있다.** 연결 중 제목줄에 「연결 끊기」 · 서버 바꾸기 · 새로고침. 끊어도 앱은 끝나지 않는다
- **연결 하나 = 화면 하나.** 연결할 때마다 웹 화면을 새로 만들고 떠나면 버린다. 떠난 연결이 늦게 보낸 메시지는 듣지 않는다
- **한/영 전환.** Caps Lock 한 번에 전환 한 번을 보낸다. 보낼 키는 서버마다 고른다
- **주소.** 스킴을 적으면 적은 대로 연다. 접속 코드가 든 주소는 주소와 코드를 나눠, 코드를 저장 · 기록 · 이력에 남기지 않는다
- **이 Mac 자신에게는 연결하지 않는다.** 자기 화면에 붙으면 누른 키가 끝없이 되돌아온다
- 페이지 요소 전체 화면을 끄고 창 전체 화면만 쓴다. 앱 이름 · 아이콘 · 식별자 · 자료 폴더를 원본과 나눴다

## 쓰기

1. 위의 칸에 주소를 적고 「연결」을 누르거나, 「서버 추가…」로 목록에 넣고 두 번 누른다.
2. 처음 연결할 때 **손쉬운 사용** 권한을 묻는다. 켜면 저절로 이어서 연결한다. 권한이 없으면 연결하지 않는다.
3. 호스트가 접속 코드를 물으면 그 컴퓨터의 TailRemote 주소 맨 끝 6자를 넣는다. 로그인은 쿠키로 남아 다음부터 묻지 않는다.

| 목록에서 | 하는 일 |
|---|---|
| `↑` `↓` · `Return` · `Delete` | 고르기 · 연결 · 지우기(확인을 받는다) |
| `⌘N` · `⌘E` · `⌘P` | 서버 추가 · 고치기 · 고정 |

원격 화면에서는 키가 모두 원격으로 가므로 도구 막대와 메뉴를 **마우스로** 누른다. 전체 화면에서는 위 끝에 마우스를 댄다.
`⌃⌥⇧⌘⎋` 는 키보드를 이 Mac 에 돌려주고 앱을 숨긴다.

### 주소

| 적은 것 | 여는 곳 |
|---|---|
| `my-mac.tailnet.ts.net` | `https` · 포트 7443 |
| `100.x.y.z:7444` | `http`(Direct) |
| `https://my-mac.tailnet.ts.net` | 적은 대로(포트 443) |
| `http://100.x.y.z:7444/t/코드` · `…?token=코드` | 주소만 열고, 코드는 로그인 양식에 한 번 대신 넣는다 |

### 한/영 전환

원격 컴퓨터에서 켜 둔 입력 소스 전환 단축키와 같은 것을 고른다.
Mac 은 `Control + Option + Space`, Windows 는 한/영 키(`Lang1`)가 기본이다. `Control + Space` 와 「그대로 Caps Lock」도 있다.

## 파일

`~/Library/Application Support/<자료 폴더>/` 에 둔다(폴더 0700 · 파일 0600).

- `servers.json` — 서버 목록과 최근 접속. 손으로 만들어도 된다. 이름과 주소만 있으면 나머지는 기본값이다.
  읽지 못하면 `servers.broken-…json` 으로 옮겨 두고 빈 목록으로 시작한다

  ```json
  {"servers": [
    {"name": "작업실", "address": "https://my-mac.tailnet.ts.net:7443/", "pinned": true},
    {"name": "노트북", "address": "my-pc.tailnet.ts.net", "kind": "windows", "languageKey": "lang1"}
  ]}
  ```

  `kind` 는 `mac` · `windows`, `languageKey` 는 `control-option-space` · `control-space` · `lang1` · `caps-lock` 이다.
- `log.txt` — 진단 기록(한국 시각). 5 MiB 를 넘으면 `log.previous.txt` 로 넘긴다. 호스트 이름과 단축키는 남고,
  접속 코드 · 클립보드 글 · 그냥 친 글자는 남지 않는다

## 키를 다루는 법

앱이 앞에 있고, 앱이 연결의 화면을 보이는 중이고, 페이지가 원격 화면을 띄웠을 때만 키를 가로챈다.
서버 목록 · 로그인 양식 · 이 앱의 대화 상자가 떠 있을 때, 다른 앱이 앞에 있을 때는 이 Mac 이 키를 받는다.

- 가로채는 동안 macOS 의 시스템 단축키를 끄고(비공개 API `CGSSetSymbolicHotKeyEnabled`), 멈추면 바로 되돌린다.
  앱이 비정상으로 꺼져도 되돌리고, 못 했으면 다음에 켤 때 되돌린다
- 끊을 때는 가로채기를 먼저 끈다. 눌린 키의 뗌과 세션 삭제는 그 뒤에 떠나는 연결에만 보낸다. 페이지가 멎어 있어도 2초 안에 버린다
- 다른 앱이 보안 입력을 쥐고 있으면 그 앱의 이름을 창 제목 아래에 알린다. 그동안 다른 앱의 전역 단축키가 먼저 동작할 수 있다
- 밝기 · 꺼내기처럼 호스트에 없는 키는 버린다. 전원 단추 · Touch ID · Caps Lock 불빛은 가로챌 수 없다

클립보드와 화면 멈춤 감시(`StreamMonitor.swift`)는 원본과 같다. 자세한 설명은 원본 README 에 있다.
화면이 멎은 것 같으면 「보기 → 영상 다시 표시」를 누른다.

## 빌드

Xcode(Swift 5.10 이상)가 있어야 한다. macOS 13 이상에서 돈다.

```sh
./build.sh                                 # 임시 서명
./build.sh "서명 신원 이름" [키체인 경로]     # 고정된 인증서로 서명
```

`build/` 에만 만들고 설치하지 않는다. 앞에 만든 앱은 `build/previous/` 로 옮긴다.
임시 서명은 빌드마다 달라져서 손쉬운 사용 권한을 다시 켜야 한다.

**앱 이름 · bundle id · 자료 폴더 이름은 `Packaging/app.env` 한 곳에서 정한다.** 아이콘은 이렇게 다시 그린다.

```sh
swift scripts/make-icon.swift <빈 작업 폴더> Packaging/AppIcon.icns
```

`scripts/make-dmg.sh` · `ensure-signing.sh` 는 원본의 배포용 스크립트다. 원본 이름과 `build.sh` 의 옛 약속에 기대므로
이 사본에서는 쓸 수 없다. 공개 배포를 정하면 그때 고친다.

| 파일 | 하는 일 |
|---|---|
| `AppDelegate.swift` | 메뉴 · 권한 · 앱이 앞에 오고 물러나는 것 |
| `ViewerController.swift` | 창 하나, 목록과 연결 화면 바꾸기, 끊는 순서 |
| `RemoteSession.swift` · `PageBridge.swift` | 연결 하나의 웹 화면 · 페이지와 주고받는 메시지 |
| `ServerListView.swift` · `ServerEditor.swift` · `RemoteToolbar.swift` | 목록 · 고치기 창 · 도구 막대 |
| `ServerStore.swift` · `HostAddress.swift` | 목록 파일 · 주소 풀기와 자기 주소 판정 |
| `KeyRouter.swift` · `KeyMap.swift` · `KeyCapture.swift` | 키 판정 · 키 이름 · 가로채기 |
| `StreamMonitor.swift` | 영상 감시(원본 그대로) |

## 시험

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test
node --test Tests/StreamMonitor.test.mjs
```

앱을 켜지 않는다. 루프백에 띄운 가짜 호스트로 연결 · 끊기 · 다시 연결을 보고, 이 Mac 의 단축키 · 클립보드 · 보안 입력은 건드리지 않는다.
`Tests/KeyRouterTests/capslock-recording.txt` 는 Caps Lock 을 실제로 15번 누른 기록에서 키 신호만 뽑은 것이다.

화면은 창을 띄우지 않고 그림으로 남겨 본다.

```sh
SHOTS_DIR=<폴더> DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --filter ScreenTests/testDrawScreens
```

## 보증 없음

이 소프트웨어는 있는 그대로 제공되며 어떤 보증도 없다. 쓰다가 생긴 손해는 쓴 사람의 책임이다. 자세한 것은 [LICENSE](LICENSE) 15 · 16조에 있다.
