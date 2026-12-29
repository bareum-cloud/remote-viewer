import AppKit
import WebKit

extension ViewerController {
    func configureAccess(_ editor: ServerEditor) throws {
        if let old = editor.original {
            try store.restoreState.check(old.id)
            editor.access.load(try codes.get(old), origin: old.address)
        } else if let current, current.origin.absoluteString == editor.addressField.stringValue,
                  let value = current.accessFlow.acceptedCode {
            editor.access.importCode(value, origin: current.origin.absoluteString)
        }
        editor.updateAccessAddress()
        editor.onSave = { [weak self, weak editor] next in
            guard let self, let editor else { return }
            let change = try editor.access.change(at: next.address)
            try self.applyEdit(old: editor.original, next: next, change: change)
            if case .replace = change, let session = self.current, session.loginShowing,
               session.origin.absoluteString == next.address {
                editor.afterSave = { [weak self, weak session] in
                    guard let self, let session, session === self.current, session.loginShowing else { return }
                    self.attempt {
                        var target = try ConnectionTarget(server: next)
                        target.requiresScreenClick = session.requiresScreenClick // Bareum
                        self.connect(target, fresh: true)
                    }
                }
            }
        }
    }

    // 두 저장소 중 하나가 실패하면 앞서 변경한 키를 되돌린다.
    func applyEdit(old: Server?, next: Server?, change: AccessChange) throws {
        guard !cleaningAccess else { throw ServerStore.Problem.cannotSave }
        if let old { try store.restoreState.check(old.id) }
        if let next { try store.restoreState.check(next.id) }
        let logout = change.requiresLogout(old: old, next: next)
        var undo: [(Server, AccessCode?)] = []
        func update(_ server: Server, _ value: AccessCode?) throws {
            let before = try codes.get(server)
            try writeAccess(value, for: server)
            undo.append((server, before))
        }
        var keyMayRemain = false
        if next == nil, let old {
            // 목록 쓰기가 실패하면 키도 그대로 둔다. 삭제에는 키를 읽을 필요가 없다.
            try store.remove(id: old.id)
            access.changed(old) // Bareum — 키 삭제에 실패해도 등록은 끝났다.
            do { try writeAccess(nil, for: old) }
            catch { keyMayRemain = true }
        } else if let next {
            do {
                var wroteCode = false
                if logout, let old {
                    try update(old, nil)
                    wroteCode = old.accessAccount == next.accessAccount
                }
                if case let .replace(value) = change {
                    try update(next, AccessCode(value))
                    wroteCode = true
                } else if !logout, access.isPaused(next), let record = try codes.get(next) {
                    // 같은 값도 쓰기를 확인하되 거절과 미결은 그대로 둔다.
                    try writeAccess(record, for: next)
                    wroteCode = true
                }
                try store.save(next)
                if wroteCode { access.savedInEditor(next) }
            } catch {
                for (server, before) in undo.reversed() { try writeAccess(before, for: server) }
                throw error
            }
        }
        if logout, let old, let host = HostAddress.parse(old.address)?.host {
            clearLogin(on: host, keyMayRemain: keyMayRemain)
        } else if keyMayRemain {
            tell(Strings.keyMayRemain)
        }
    }

    private func clearLogin(on host: String, keyMayRemain: Bool) {
        cleaningAccess = true
        if let current, HostAddress.parse(current.origin.absoluteString)?.host == host { disconnect() }
        afterLeaving { [self] in
            cookieCleanup.clear(dataStore.httpCookieStore, host: host) { [self] cleared in
                cleaningAccess = false
                var warnings: [String] = []
                if !cleared {
                    markLogoutUnknown(on: host)
                    warnings.append(Strings.cookiesUnconfirmed)
                } else if logoutResult(on: host) == .unknown {
                    warnings.append(Strings.logoutUnconfirmed)
                }
                if keyMayRemain { warnings.append(Strings.keyMayRemain) }
                if !warnings.isEmpty { tell(warnings.joined(separator: "\n")) }
                let done = afterAccessCleanup
                afterAccessCleanup = nil
                done?()
            }
        }
    }
}

/// 조회와 모든 삭제에 한도를 한 번만 건다. 늦은 조회로 새 로그인의 쿠키를 지우지 않는다.
struct CookieCleanup {
    var limit: TimeInterval = 2
    var read: (WKHTTPCookieStore, @escaping ([HTTPCookie]) -> Void) -> Void = { $0.getAllCookies($1) }
    var delete: (WKHTTPCookieStore, HTTPCookie, @escaping () -> Void) -> Void = { $0.delete($1, completionHandler: $2) }

    func clear(_ jar: WKHTTPCookieStore, host: String, completion: @escaping (Bool) -> Void) {
        var pending: ((Bool) -> Void)? = completion
        func finish(_ cleared: Bool) {
            let done = pending
            pending = nil
            done?(cleared)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + limit) { finish(false) }
        read(jar) { cookies in
            guard pending != nil else { return }
            let group = DispatchGroup()
            for cookie in cookies where HostDefaults.matches(cookie, host: host) {
                group.enter()
                delete(jar, cookie) { group.leave() }
            }
            group.notify(queue: .main) { finish(true) }
        }
    }
}
