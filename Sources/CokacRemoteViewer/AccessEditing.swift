import AppKit
import WebKit

extension ViewerController {
    func configureAccess(_ editor: ServerEditor) throws {
        if let old = editor.original { editor.access.load(try codes.get(old)) }
        editor.onSave = { [weak self, weak editor] next in
            guard let self, let editor else { return }
            let change = try editor.access.change()
            try self.applyEdit(old: editor.original, next: next, change: change)
            if case .replace = change, let session = self.current, session.loginShowing,
               session.origin.absoluteString == next.address {
                editor.afterSave = { [weak self, weak session] in
                    guard let self, let session, session === self.current, session.loginShowing else { return }
                    self.attempt { self.connect(try ConnectionTarget(server: next), fresh: true) }
                }
            }
        }
    }

    // 두 저장소 중 하나가 실패하면 앞서 변경한 키를 되돌린다.
    func applyEdit(old: Server?, next: Server?, change: AccessChange) throws {
        guard !cleaningAccess else { throw ServerStore.Problem.cannotSave }
        let logout = change.requiresLogout(old: old, next: next)
        var undo: [(Server, AccessCode?)] = []
        func update(_ server: Server, _ value: AccessCode?) throws {
            let before = try codes.get(server)
            try codes.put(value, for: server)
            undo.append((server, before))
        }
        do {
            if logout, let old { try update(old, nil) }
            if case let .replace(value) = change, let next { try update(next, AccessCode(value)) }
            if let next { try store.save(next) }
            else if let old { try store.remove(id: old.id) }
        } catch {
            for (server, before) in undo.reversed() { try codes.put(before, for: server) }
            throw error
        }
        if logout, let old, let host = HostAddress.parse(old.address)?.host {
            clearLogin(on: host)
        }
    }

    private func clearLogin(on host: String) {
        cleaningAccess = true
        if let current, HostAddress.parse(current.origin.absoluteString)?.host == host { disconnect() }
        afterLeaving { [self] in
            let jar = dataStore.httpCookieStore
            jar.getAllCookies { cookies in
                let pending = DispatchGroup()
                for cookie in cookies where cookie.name == "tr_direct" &&
                    cookie.domain.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]")) == host {
                    pending.enter()
                    jar.delete(cookie) { pending.leave() }
                }
                pending.notify(queue: .main) {
                    self.cleaningAccess = false
                    self.afterAccessCleanup?()
                    self.afterAccessCleanup = nil
                }
            }
        }
    }
}
