# 출처와 고친 것

[English](ORIGIN.md)

**Bareum Remote Viewer는 CokacRemote Viewer(cokactail-viewer)를 고친 수정본입니다.** 바름클라우드(Bareum Cloud)가
**2026년 12월 23일**부터 **2026년 12월 29일**까지 고쳤습니다. 저희의 첫 커밋과 이 문서를 더한 커밋의 날짜이며 한국 시각입니다.

git과 파일, 공개 GitHub 저장소에서 2026년 12월 29일에 확인한 사실만 적었습니다. 법적 판단은 적지 않습니다. 확인하지 못한 것은 끝에 적었습니다.

## 코드의 출처

### cokactail-viewer: 이 앱의 바탕

| | |
|---|---|
| 저장소 | https://github.com/kstost/cokactail-viewer |
| 커밋 | [`2adb4be01f42d0b1ad82ef227162d65c2c1d0409`](https://github.com/kstost/cokactail-viewer/commit/2adb4be01f42d0b1ad82ef227162d65c2c1d0409), 2026년 12월 23일 08:42(한국 시각) |
| 버전 | 1.0.10, 태그 `v1.0.10` |
| 처음 가져온 커밋 | [`23a69c80d6dfe8b1bb4be1473b3b087d3f5f6ac6`](https://github.com/kstost/cokactail-viewer/commit/23a69c80d6dfe8b1bb4be1473b3b087d3f5f6ac6), 2026년 12월 22일, 버전 1.0.9. 저희의 1.1.0이 여기에서 시작했습니다. 1.0.10은 2026년 12월 23일 커밋 `8c404da`로 합쳤습니다 |
| 저작권 표시 | 그 커밋에는 저작권 줄도 NOTICE 파일도 없습니다. 커밋 작성자는 Seungtae Kim(GitHub: kstost)입니다. 저희 `NOTICE`와 앱 정보 창의 「Copyright (C) 2026 Seungtae Kim (kstost) and contributors」는 저희가 적은 문구입니다 |
| 라이선스 | GNU AGPL 3.0. 그 저장소의 `LICENSE`와 README에 있습니다 |
| 쓴 곳 | 아래에 새로 만들었다고 적은 파일을 뺀 저장소 전체 |

그 커밋의 cokactail-viewer에는 다른 사람의 코드 목록이 없습니다. 선택해서 돌리는 `Tests/playout/` 시험에는 cokactail이나 TailRemote의
`tailrtc` 폴더가 필요한데, 그쪽에도 이 저장소에도 들어 있지 않습니다.

### 더 가져온 것이 있나

저희가 더한 코드를 [cokactail](https://github.com/kstost/cokactail) 커밋 `5ccc0c6`, TailRemote 커밋 `f35f252`, macism 4.0.0의 전체에
대어 40자 이상 같은 줄을 찾았습니다. `ServerListView.swift`에서 흔히 쓰는 AppKit 배치 호출 여섯 줄만 나왔습니다. 이 방법으로는 고쳐 쓴
코드나, 대어 보지 않은 프로젝트의 코드는 찾지 못합니다.

앱에 보이는 웹 화면은 연결한 호스트가 보내는 것이며 이 저장소에 들어 있지 않습니다.

## 고친 것

1.0.0부터 1.0.10까지는 cokactail-viewer의 버전입니다. 저희 버전은 1.1.0부터입니다.

| 버전 | 날짜 | 사용자가 보는 차이 |
|---|---|---|
| 1.1.0 | 2026년 12월 23일 | 서버 목록이 시작 화면이고 저절로 연결하지 않습니다. 앱을 끝내지 않고 연결을 끊습니다. 한/영 전환 키를 서버마다 정합니다. 접속 코드를 주소와 나눕니다. 이름, 아이콘, 자료 폴더를 나누었습니다 |
| 1.2.0 | 2026년 12월 24일 | cokactail-viewer 1.0.10을 바탕으로 합니다. 이름이 Bareum Remote Viewer입니다. 액세스 키를 키체인에 저장하고, 목록에 서버 상태를 표시하고, 한국어와 영어를 지원하고, Bareum Remote의 포트를 알아봅니다 |
| 1.2.1 | 2026년 12월 28일 | 원격 Mac에서 Caps Lock을 길게 누르면 대문자를 고정합니다. 끝나면 이 Mac의 Caps Lock 상태를 되돌립니다 |
| 1.2.2 | 2026년 12월 28일 | Bareum Remote에서 고른 기기를 이 앱으로 엽니다. 먼저 묻고, 화면을 눌러야 입력이 시작됩니다. build 19에서 Caps Lock 길게 누르기를 고쳤습니다 |
| 1.2.3 | 2026년 12월 29일 | 공개 문서와 Viewer 꾸러미 자동 검사를 고치고, 서명을 확인한 뒤 앱을 교체하게 했습니다. 원격 입력을 켜기 전 로그인 화면에서도 호스트의 소스 링크를 열 수 있습니다 |
| 1.3.0 | 2026년 12월 29일 | 여섯 칸 로그인을 지원하고, 저장한 코드의 반복 자동 전송을 막고, 연결을 끊을 때 진행 중인 인증 결과를 처리합니다 |
| 1.4.0 | 2026년 12월 29일 | 통한 접속 코드를 저장하고, 서버와 코드를 암호로 잠근 파일로 백업하고 복원합니다. 로그인 화면에 서버 이름을 보입니다 |

전체 목록은 [CHANGELOG.ko.md](CHANGELOG.ko.md)에 있습니다.

### 파일

Viewer 1.2.3까지 cokactail-viewer `2adb4be`와 견주어 73개를 만들고 17개를 고치고 2개를 지웠습니다.

**새로 만든 것**

- `Sources/CokacRemoteViewer/`: 26개. `PageBridge.swift`와 `RemoteSession.swift`에는 cokactail-viewer의 `ViewerController.swift`에서
  옮긴 코드가 있습니다
- `Tests/`: 24개
- `scripts/make-icon.swift`, `scripts/rollback-list.swift`, `scripts/swap-app.c`, `scripts/install-viewer.sh`, `scripts/upstream-check.sh`
- `Packaging/AppIcon.icns`, `Packaging/Credits.html`, `Packaging/app.env`
- `.github/`: 4개
- `CHANGELOG.md`, `CHANGELOG.ko.md`, `CONTRIBUTING.md`, `INSTALL.md`, `INSTALL.ko.md`, `NOTICE`, `ORIGIN.md`, `ORIGIN.ko.md`, `README.ko.md`, `SECURITY.md`, `TRADEMARKS.md`

**고친 것**

- `Sources/CokacRemoteViewer/`의 `AppDelegate.swift`, `KeyCapture.swift`, `KeyRouter.swift`, `Log.swift`, `StreamMonitor.swift`,
  `ViewerController.swift`, `main.swift`
- `Tests/KeyRouterTests/KeyRouterTests.swift`, `Tests/StreamMonitor.test.mjs`
- `build.sh`, `scripts/ensure-signing.sh`, `scripts/make-dmg.sh`, `scripts/signing.env.example`
- `.gitignore`, `Package.swift`, `Packaging/Info.plist`, `README.md`

**지운 것**

- `Packaging/CokacRemoteViewer.icns`. cokactail-viewer의 아이콘입니다
- `Tests/KeyRouterTests/CapsLockRemapTests.swift`

직접 확인하는 명령은 다음과 같습니다.

```sh
git diff --no-renames --name-status 2adb4be01f42d0b1ad82ef227162d65c2c1d0409 HEAD
```

### 그대로 둔 것

`git diff`로 cokactail-viewer `2adb4be`와 같다는 것을 확인했습니다.

- `LICENSE`
- `Sources/CokacRemoteViewer/KeyMap.swift`
- `Sources/CokacRemoteViewer/CapsLockRemap.swift`. 나중에 합치기 쉽도록 남겨 두었고 이 앱의 다른 코드는 쓰지 않습니다
- `Tests/playout/`

## 이름과 아이콘

CokacRemote, cokactail, TailRemote는 각 소유자의 이름입니다. Bareum Remote Viewer는 이들과 **제휴 관계가 없으며 보증, 후원, 지원을 받지
않습니다.** 코드의 출처와 함께 쓸 수 있는 것을 밝히려고 이름을 적었습니다. [TRADEMARKS.md](TRADEMARKS.md)를 보십시오.

- **앱에는 cokactail-viewer, CokacRemote, TailRemote의 아이콘이나 로고 파일이 들어 있지 않습니다.** 앱 아이콘
  `Packaging/AppIcon.icns`는 `scripts/make-icon.swift`가 그린 것이고, 둘 다 저희가 커밋 `9d7ffb7`로 넣었습니다.
- TailRemote나 Bareum Remote 호스트의 웹 화면에는 TailRemote의 아이콘이 보일 수 있습니다. 호스트가 보내는 것입니다.
- Swift 모듈과 소스 폴더의 이름은 아직 `CokacRemoteViewer`입니다.

## 저작권 표시, 라이선스, 작성자 기록

- `LICENSE`는 cokactail-viewer의 것과 한 글자도 다르지 않습니다.
- 저희가 고친 소스 파일은 cokactail-viewer에서도 머리에 저작권 줄이 없습니다. 남기거나 잃을 줄이 없었습니다.
- cokactail-viewer의 무보증 고지는 [README.ko.md](README.ko.md#cokactail-viewer의-무보증-고지)에 전문을 그대로 두었습니다.
- 빌드한 앱마다 `LICENSE`와 `NOTICE`가 들어갑니다.
- `2adb4be`까지의 cokactail-viewer 커밋 36개가 작성자와 해시를 바꾸지 않은 채 이 저장소에 있습니다.

## 소스 안내

AGPL 3.0의 13조는 고친 버전을 네트워크로 쓰는 사람에게 소스를 제공하는 것에 관한 조항입니다.

- 소스는 https://github.com/bareum-cloud/remote-viewer 에 있습니다.
- **앱 정보 창에 그 URL로 가는 링크가 있습니다**(`Packaging/Credits.html`).
- 이 앱은 설치한 Mac에서 쓰는 앱입니다. 다른 사람에게 화면을 보내지 않습니다.

## 확인하지 못한 것

- cokactail-viewer를 만든 사람이 직접 적은 저작권 줄
- cokactail-viewer가 밝힌 것 말고 다른 사람의 코드가 더 들어 있는지
