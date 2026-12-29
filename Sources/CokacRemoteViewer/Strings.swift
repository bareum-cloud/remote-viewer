import Foundation

/// 앱이 그리는 화면의 한국어·영어 문구를 모은다.
enum Strings {
    static let korean = usesKorean(Locale.preferredLanguages)

    static func usesKorean(_ languages: [String]) -> Bool {
        for language in languages {
            switch language.lowercased().split(whereSeparator: { $0 == "-" || $0 == "_" }).first {
            case "ko": return true
            case "en": return false
            default: continue
            }
        }
        return false
    }

    private static func text(_ ko: String, _ en: String, korean: Bool = korean) -> String {
        korean ? ko : en
    }

    static let lockFailure = text("앱의 단일 실행 잠금을 열지 못했습니다.\n", "Could not acquire the single-instance lock.\n")
    static let cannotSave = text("서버 목록을 저장하지 못했습니다. 디스크 여유 공간과 폴더 권한을 확인해 주세요.", "Could not save the server list. Check available disk space and folder permissions.")
    static let listUnavailable = text("서버 목록을 읽지 못했습니다. 파일과 폴더 권한을 확인해 주세요.", "Could not read the server list. Check the file and folder permissions.")
    static let accessibilityRequired = text("손쉬운 사용 권한이 필요합니다", "Accessibility permission is required")
    static let openSettings = text("시스템 설정 열기", "Open System Settings")
    static let cancel = text("취소", "Cancel")
    static let allowAccessibility = text("손쉬운 사용 권한 허용…", "Allow Accessibility…")
    static let confirmExternal = text("이 주소에 연결할까요?", "Connect to this address?") // Bareum
    static let confirmSwitch = text("지금 연결을 끊고 이 주소에 연결할까요?", "Disconnect and connect to this address?") // Bareum
    static let clickToControl = text("화면을 누르면 조작을 시작합니다", "Click the screen to start controlling the remote computer.") // Bareum
    static let connect = text("연결", "Connect")
    static let disconnect = text("연결 끊기", "Disconnect")
    static let showServers = text("서버 목록 보기", "Show Server List")
    static let addCurrent = text("이 서버를 목록에 추가…", "Add This Server…")
    static let reload = text("새로고침", "Reload")
    static let addServerMenu = text("서버 추가…", "Add Server…")
    static let editSelected = text("고른 서버 수정…", "Edit Selected Server…")
    static let pin = text("맨 위에 고정", "Pin to Top")
    static let unpin = text("고정 해제", "Unpin")
    static let deleteSelected = text("고른 서버 지우기…", "Remove Selected Server…")
    static let editMenu = text("편집", "Edit")
    static let undo = text("실행 취소", "Undo")
    static let redo = text("실행 복귀", "Redo")
    static let cut = text("오려두기", "Cut")
    static let copy = text("복사하기", "Copy")
    static let paste = text("붙여넣기", "Paste")
    static let selectAll = text("모두 선택", "Select All")
    static let view = text("보기", "View")
    static let refreshVideo = text("영상 다시 표시", "Show Video Again")
    static let fullScreen = text("전체 화면", "Full Screen")
    static let window = text("윈도우", "Window")
    static let minimize = text("최소화", "Minimize")
    static let nameHint = text("비워 두면 주소를 이름으로 씁니다", "Leave blank to use the address as the name")
    static let addressHint = text("remote.example 또는 100.x.y.z:\(HostDefaults.defaultPort)", "remote.example or 100.x.y.z:\(HostDefaults.defaultPort)")
    static let name = text("이름", "Name")
    static let address = text("주소", "Address")
    static let kind = text("종류", "Type")
    static let languageKey = text("한/영 전환으로 보낼 키", "Key to Send When Switching Input Sources")
    static let addServer = text("서버 추가", "Add Server")
    static let editServer = text("서버 수정", "Edit Server")
    static let languageHelp = text("Caps Lock을 짧게 누르면 선택한 한/영 키를 보냅니다. ‘Caps Lock 신호 그대로’는 Caps Lock 키를 보냅니다.",
                                   "A short press sends the selected input source shortcut. Send Raw Caps Lock sends the Caps Lock key itself.")
    static let languageSwitch = text("한/영 전환", "Switch Input Source")
    static let save = text("저장", "Save")
    static let online = text("켜짐", "Online")
    static let onlineHelp = text("서버가 응답했습니다.", "The server responded.")
    static let offline = text("꺼짐", "Offline")
    static let offlineHelp = text("서버가 연결을 받지 않거나 응답하지 않았습니다.", "The server refused the connection or did not respond.")
    static let unknown = text("확인 못 함", "Unknown")
    static let invalidProbeAddress = text("서버 주소를 읽지 못했습니다.", "The server address could not be read.")
    static let badAddress = text("주소를 알아보지 못했습니다. remote.example 이나 100.x.y.z:\(HostDefaults.defaultPort) 처럼 적어 주세요.", "Check the address. Use a name such as remote.example or an address such as 100.x.y.z:\(HostDefaults.defaultPort).")
    static let timedOut = text("응답이 없습니다. 그 컴퓨터가 켜져 있는지, Tailscale 이 연결되어 있는지 확인해 주세요.", "No response. Check that the computer is on and Tailscale is connected.")
    static let hostNotFound = text("그 이름의 컴퓨터를 찾지 못했습니다. 주소와 Tailscale 연결을 확인해 주세요.", "Could not find a computer with that name. Check the address and Tailscale connection.")
    static let hostNotListening = text("컴퓨터에는 닿았지만 원격 접속 앱이 받지 않습니다. 실행 중인지, 포트가 맞는지 확인해 주세요.", "The computer was reached, but its remote access app refused the connection. Check that it is running and that the port is correct.")
    static let blockedHTTP = text("macOS가 이 HTTP 주소의 상태 조회를 차단했습니다.", "macOS blocked the status check over HTTP.")
    static let noNetwork = text("이 Mac 이 네트워크에 연결되어 있지 않습니다.", "This Mac is offline.")
    static let networkLost = text("연결이 도중에 끊어졌습니다.", "The network connection was lost.")
    static let tlsFailed = text("보안 연결(https)을 맺지 못했습니다. Direct 주소라면 http:// 를 붙이거나 포트 \(HostDefaults.lanPortsText) 중 하나로 적어 주세요.", "Could not establish an HTTPS connection. For a Direct address, use http:// or one of these ports (\(HostDefaults.lanPortsText)).")
    static let ok = text("확인", "OK")
    static let connectAddress = text("연결할 주소", "Address to Connect To")
    static let connectEntered = text("적은 주소에 연결", "Connect to Entered Address")
    static let servers = text("서버 목록", "Server List")
    static let listHelp = text("화살표로 고르고 Return 으로 연결합니다. Delete 로 지웁니다.", "Use the arrow keys to select, Return to connect, and Delete to remove.")
    static let savedServers = text("내 서버", "My Servers")
    static let recent = text("최근 접속", "Recent")
    static let close = text("닫기", "Close")
    static let retry = text("다시 시도", "Retry")
    static let backToScreen = text("화면으로 돌아가기", "Return to Screen")
    static let editActionMenu = text("수정…", "Edit…")
    static let removeMenu = text("지우기…", "Remove…")
    static let addToSaved = text("내 서버에 추가…", "Add to My Servers…")
    static let removeRecent = text("최근 접속에서 지우기", "Remove from Recent")
    static let emptyList = text("아직 저장한 서버가 없습니다. 「서버 추가」로 넣거나 위에 주소를 적어 연결해 주세요.", "No saved servers. Add a server or enter an address above to connect.")
    static let edit = text("수정", "Edit")
    static let add = text("추가", "Add")
    static let pinned = text("고정됨", "Pinned")
    static let more = text("더 보기", "More")
    static let switchServer = text("서버 바꾸기", "Switch Server")
    static let switchServerHelp = text("다른 서버로 바꿉니다", "Switch to another server")
    static let disconnectHelp = text("연결을 끊고 서버 목록으로 돌아갑니다", "Disconnect and return to the server list")
    static let server = text("서버", "Server")
    static let reloadHelp = text("이 서버에 새로 연결합니다", "Reconnect to this server")
    static let lang1 = text("한/영 키 (Lang1)", "Korean/English Key (Lang1)")
    static let rawCapsLock = text("Caps Lock 신호 그대로", "Send Raw Caps Lock")
    static let capsLockHelp = text("원격 Mac에서 Caps Lock을 0.5초 이상 길게 눌렀다 떼면 대문자 고정이 켜집니다. 다시 짧게 누르면 풀립니다.", // Bareum
                                   "On a remote Mac, hold Caps Lock for at least half a second and release it to lock uppercase typing. Tap again to unlock.") // Bareum
    static let capsLockOn = text("대문자 고정 켜짐", "Caps Lock On")
    static let needsAccessibility = text("⚠︎ 손쉬운 사용 권한이 필요합니다", "⚠︎ Accessibility permission is required")
    static let tapUnavailable = text("⚠︎ 이 Mac에 키를 보냅니다. 키보드 가로채기를 복구하는 중입니다", "⚠︎ Keys go to this Mac while keyboard capture is being restored")
    static let anotherApp = text("다른 앱", "Another app")
    static let connecting = text("연결하는 중…", "Connecting…")
    static let selfConnection = text("이 Mac 자신의 주소입니다. 자기 화면에 연결하면 누른 키가 끝없이 되돌아와서 연결하지 않습니다.", "This address points to this Mac. A connection would send each keystroke back in a loop.")
    static let contentClosed = text("원격 화면을 그리는 프로세스가 꺼져 연결을 끊었습니다.", "The process displaying the remote screen stopped, so the connection was closed.")
    static let contentClosedAgain = text("화면을 그리는 프로세스가 연달아 꺼졌습니다.", "The process displaying the screen stopped again.")
    static let remove = text("지우기", "Remove")
    static let upstreamCredit = text("CokacRemote Viewer 1.0.10 기반", "Based on CokacRemote Viewer 1.0.10")
    static let streamHelp = text("연결이 시작되지 않았습니다. 로컬 네트워크 허용 창이 떴다면 허용해 주세요. 그런 다음 새로고침을 눌러 주세요. (시스템 설정 → 개인정보 보호 및 보안 → 로컬 네트워크)", "The connection did not start. If you see a Local Network prompt, allow access and then select Reload. (System Settings → Privacy & Security → Local Network)")

    static func duplicate(_ name: String) -> String {
        text("같은 주소가 이미 「\(name)」(으)로 목록에 있습니다.", "This address is already saved as “\(name)”.")
    }

    static func accessibilityHelp(_ name: String) -> String {
        text("누른 키를 모두 원격 컴퓨터로 보내려면 이 권한이 있어야 합니다.\n\n시스템 설정 → 개인정보 보호 및 보안 → 손쉬운 사용에서 「\(name)」을(를) 켜 주세요. 켜면 저절로 이어서 연결합니다.", "Accessibility lets the viewer send all keystrokes to the remote computer.\n\nIn System Settings → Privacy & Security → Accessibility, enable “\(name)”. The connection will then resume.")
    }

    static func about(_ name: String) -> String {
        text("\(name) 정보", "About \(name)")
    }

    static func returnToMac(_ chord: String) -> String {
        text("Mac으로 돌아가기: \(chord)", "Return to Mac: \(chord)")
    }

    static func hide(_ name: String) -> String {
        text("\(name) 가리기", "Hide \(name)")
    }

    static func quit(_ name: String) -> String {
        text("\(name) 종료", "Quit \(name)")
    }

    static func probeHTTP(_ code: Int) -> String {
        text("상태 요청에 HTTP \(code) 응답이 왔습니다.", "The status request returned HTTP \(code).")
    }

    static func pageError(_ code: Int) -> String {
        text("페이지를 열지 못했습니다(오류 \(code)).", "Could not open the page (error \(code)).")
    }

    static func connectionError(_ code: Int) -> String {
        text("연결하지 못했습니다(오류 \(code)).", "Could not connect (error \(code)).")
    }

    static func connectedTo(_ name: String) -> String {
        text("「\(name)」에 연결되어 있습니다.", "Connected to “\(name)”.")
    }

    static func moreFor(_ name: String) -> String {
        text("\(name) 더 보기", "More for \(name)")
    }

    static func connectTo(_ name: String) -> String {
        text("\(name)에 연결", "Connect to \(name)")
    }

    static func serverAction(_ name: String, _ action: String) -> String {
        text("\(name) \(action)", "\(action) \(name)")
    }

    static func listReadFailure(_ name: String) -> String {
        text("서버 목록 파일을 읽지 못해 「\(name)」(으)로 옮겨 두고 빈 목록으로 시작합니다.", "The server list could not be read. It was moved to “\(name)” and an empty list was opened.")
    }

    static func secureInput(_ holder: String) -> String {
        text("⚠︎ \(holder)이(가) 보안 입력을 켜 두어 이 Mac의 전역 단축키가 먼저 동작할 수 있습니다", "⚠︎ Secure input is active in \(holder). Shortcuts may act on this Mac first.")
    }

    static func confirmRemove(_ name: String) -> String {
        text("「\(name)」을(를) 목록에서 지울까요?", "Remove “\(name)” from the list?")
    }

    static func connectingTo(_ name: String) -> String {
        text("\(name)에 연결하는 중입니다", "Connecting to \(name)")
    }

    static func loginHelp(serverName: String, korean: Bool = korean) -> [String: String] {
        [
            "title": text("「\(serverName)」의 접속 코드를 넣어 주세요", "Enter the access code for “\(serverName)”", korean: korean),
            "detail": text(
                "조작할 컴퓨터에서 링크를 복사한 뒤, 이 앱의 서버 수정 → 액세스 키 칸에 붙여 주세요. 여기에는 주소 끝 /t/ 뒤의 6자를 넣어도 됩니다.",
                "Copy the link on the computer you want to control, then paste it into Edit Server → Access Key. You can also enter the six characters after /t/ here.",
                korean: korean),
            "edit": text("서버 수정", "Edit Server", korean: korean),
            "differentAddress": text(
                "지금 연결한 주소와 달라서 넣지 않았습니다. 접속 코드만 넣어 주세요.",
                "This link points to a different server. Enter just the access code.",
                korean: korean),
            "noCode": text(
                "주소에서 접속 코드를 하나로 확인할 수 없어 넣지 않았습니다. 접속 코드만 넣어 주세요.",
                "The link did not contain a single access code. Enter just the access code.",
                korean: korean),
        ]
    }

    static func javascriptLiteral(_ text: String) -> String {
        guard let data = try? JSONEncoder().encode(text) else { return "\"\"" }
        return String(decoding: data, as: UTF8.self)
    }
}

extension Strings {
    static func keychainError(_ status: Int32) -> String {
        text("키체인에 접근하지 못했습니다(오류 \(status)).", "Unable to access the keychain (error \(status)).")
    }
}

extension Strings {
    static let saveAccess = text("이 코드를 저장할까요?", "Save this access code?")
    static let skipSave = text("저장 안 함", "Don’t Save")
}

extension Strings {
    static let accessKey = text("액세스 키", "Access Key")
    static let revealAccess = text("보기", "Show")
    static let hideAccess = text("가리기", "Hide")
    // Bareum — 준비 실패와 오입력을 구분하지 않는 호스트도 있다.
    static let accessRejected = text("인증되지 않았습니다. 접속 코드를 확인해 주세요.", "Sign-in failed. Check the access code.")
    static let accessStorageFailure = text("키체인 오류로 접속 코드를 저장하지 못했습니다.", "Keychain error. The access code could not be saved.")
    static let accessAddressChanged = text("주소가 달라져 코드를 비웠습니다. 새 주소의 코드를 넣어 주세요.",
                                           "The address changed. Enter the code for the new address.")
    static func accessWait(_ seconds: Int) -> String {
        text("\(seconds)초 뒤 저장한 코드로 들어갑니다. 지금 직접 넣어도 됩니다.",
             "Signing in with the saved code in \(seconds) seconds. You can also enter it now.")
    }
    static let accessPending = text("결과를 확인하지 못했습니다. 직접 입력해 주세요.", "Sign-in unconfirmed. Enter the code manually.")
    static let accessRetry = text("잠시 후 다시 시도해 주세요.", "Please try again later.")
    static let accessExpired = text("직접 접속 시간이 만료됐습니다.", "Direct access has expired.")
    static let invalidAccess = text("액세스 키 또는 접속 코드가 든 링크를 넣어 주세요.", "Enter an access key or a link containing a code.")
    static let confirmAccessRemoval = text("기존 액세스 키와 로그인 쿠키를 지울까요?", "Remove the previous access key and sign-in cookie?")
    static let logoutUnconfirmed = text("이 컴퓨터의 로그인은 지웠습니다. 원격 쪽 연결은 스스로 끊길 때까지 남을 수 있습니다",
                                        "Sign-in was cleared on this computer. The remote connection may remain until it times out.")
    static let cookiesUnconfirmed = text("로그인 쿠키를 지웠는지 확인하지 못했습니다. 이 컴퓨터의 로그인과 원격 연결이 남아 있을 수 있습니다.",
                                         "Could not confirm removal of sign-in cookies. Local sign-in and the remote connection may remain active.")
    static let keyMayRemain = text("서버를 지웠습니다. 액세스 키가 키체인에 남아 있을 수 있습니다.",
                                   "The server was removed. Its access key may remain in the keychain.")
    static let logoutHelp = text("이 호스트에 연결되어 있으면 먼저 끊습니다. 기존 액세스 키와 로그인 쿠키를 지우면 같은 호스트의 다른 포트 서버도 함께 로그아웃됩니다.",
                                 "Any connection to this host will be closed first. Removing the old access key and sign-in cookie also signs you out of servers on other ports of this host.")
    static func importedAccess(_ address: String) -> String {
        text("\(address)의 링크에서 가져온 코드입니다.", "Code from the link for \(address).")
    }
    static func accessLinkAddressMismatch(_ address: String) -> String {
        text("입력한 서버 주소가 링크의 주소(\(address))와 다릅니다.",
             "The server address differs from the address in the link (\(address)).")
    }
}

// 백업과 복원
extension Strings {
    private static func count(_ number: Int, _ noun: String) -> String {
        "\(number) \(noun)\(number == 1 ? "" : "s")"
    }

    static let backUpMenu = text("서버와 접속 코드 백업…", "Back Up Servers and Access Codes…")
    static let restoreMenu = text("백업에서 복원…", "Restore from Backup…")
    static let backupTitle = text("백업 파일을 잠글 암호를 정해 주세요", "Choose a password for the backup file")
    static let backupPassword = text("암호(10자 이상)", "Password (10 or more characters)")
    static let confirmPassword = text("암호 확인", "Confirm Password")
    static let password = text("암호", "Password")
    static let backUp = text("백업", "Back Up")
    static let backupShortPassword = text("암호를 10자 이상 넣어 주세요.", "Use a password with 10 or more characters.")
    static let backupPasswordMismatch = text("두 암호가 서로 다릅니다.", "The passwords do not match.")
    static let backupFailed = text("백업 파일을 저장하지 못했습니다.", "Could not save the backup file.")
    static let restoreTitle = text("이 백업의 암호를 넣어 주세요", "Enter the password for this backup")
    static let openBackup = text("열기", "Open")
    static let restore = text("복원", "Restore")
    static let restoreConfirm = text("백업에서 복원할까요?", "Restore from this backup?")
    static let restoreUnreadable = text("지금 코드를 읽지 못한 서버입니다. 백업의 코드로 바꿀 서버만 선택해 주세요.",
                                        "The current codes cannot be read. Select only the servers that should use the backup codes.")
    static let restoreNothing = text("이 백업에서 추가하거나 채울 것이 없습니다.", "There is nothing to add or fill in from this backup.")
    static let backupDamaged = text("암호가 다르거나 파일이 손상되었습니다.", "The password is wrong or the file is damaged.")
    static let backupNewer = text("더 새 버전에서 만든 백업입니다. 앱을 업데이트해 주세요.", "This backup was made by a newer version. Update the app.")
    static let backupWrongFile = text("Bareum Remote Viewer 백업 파일이 아닙니다.", "This is not a Bareum Remote Viewer backup.")
    static let restoreFailed = text("복원하지 못했습니다. 서버와 접속 코드는 전과 같습니다.",
                                    "Could not restore. Your servers and access codes are unchanged.")
    static let restoreUnfinished = text("복원을 끝내지 못했습니다. 앱을 다시 열면 복원 전으로 되돌립니다.",
                                        "The restore did not finish. Reopen the app to go back to how it was before.")
    static let restoreUndone = text("끝나지 않은 복원을 되돌렸습니다. 백업에서 다시 복원할 수 있습니다.",
                                    "An unfinished restore was undone. You can restore from the backup again.")

    static func backupInvalidRow(_ row: AccessBackup.InvalidRow, korean: Bool = korean) -> String {
        switch row.reason {
        case .address:
            return text("「\(row.name)」 서버에 저장된 주소의 형식이 올바르지 않아 백업할 수 없습니다.",
                        "Cannot create the backup because the saved address for “\(row.name)” has an invalid format.",
                        korean: korean)
        case .duplicateAddress:
            return text("「\(row.name)」 서버의 주소가 다른 서버와 같아 백업할 수 없습니다.",
                        "Cannot create the backup because “\(row.name)” has the same address as another server.",
                        korean: korean)
        case .code:
            return text("「\(row.name)」 서버에 저장된 접속 코드의 형식이 올바르지 않아 백업할 수 없습니다.",
                        "Cannot create the backup because the saved access code for “\(row.name)” has an invalid format.",
                        korean: korean)
        }
    }

    static func backupDetail(servers: Int, codes: Int, korean: Bool = korean) -> String {
        text("서버 \(servers)개와 접속 코드 \(codes)개를 담습니다. 이 파일과 암호가 있으면 누구나 이 컴퓨터들에 접속할 수 있습니다. 암호를 잊으면 파일을 열 수 없습니다.",
             "Includes \(count(servers, "server")) and \(count(codes, "access code")). Anyone with this file and its password can connect to these computers. The file cannot be opened without the password.",
             korean: korean)
    }

    static func backupMissing(_ names: [String], korean: Bool = korean) -> String {
        text("접속 코드가 저장되지 않은 서버: ", "No saved access code: ", korean: korean) + names.joined(separator: ", ")
    }

    static func backupOmissions(_ backup: AccessBackup, korean: Bool = korean) -> String {
        var unsaved = [String](), rejected = [String]()
        for row in backup.rows where row.code == nil {
            if backup.rejectedAddresses.contains(row.address) { rejected.append(row.name) }
            else { unsaved.append(row.name) }
        }
        var lines = unsaved.isEmpty ? [] : [backupMissing(unsaved, korean: korean)]
        if !rejected.isEmpty {
            let names = rejected.joined(separator: ", ")
            lines.append(text("\(names) 서버가 거절한 접속 코드는 백업에서 제외합니다.",
                              "The backup excludes access codes rejected by \(names).", korean: korean))
        }
        return lines.joined(separator: "\n")
    }

    static func restoreDetail(additions: Int, fills: Int, korean: Bool = korean) -> String {
        text("새 서버 \(additions)개를 추가하고, 이미 있는 서버 \(fills)개의 없거나 틀린 접속 코드를 채웁니다. 다른 서버는 바꾸지 않습니다.",
             "Adds \(count(additions, "new server")) and fills in missing or incorrect access codes for \(count(fills, "existing server")). Other servers stay as they are.",
             korean: korean)
    }

    static func restoreConflicts(_ number: Int, korean: Bool = korean) -> String {
        text("접속 코드가 다른 서버 \(number)개도 백업의 코드로 바꾸기",
             "Also replace different access codes on \(count(number, "server"))", korean: korean)
    }
}
