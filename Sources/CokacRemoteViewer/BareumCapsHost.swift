import WebKit

/// 입력 채널이 준비된 뒤 그 연결의 쿠키로 확인한다. 페이지의 fetch와 메시지 처리기를 쓰지 않는다.
final class BareumCapsHost {
    private var revision = 0

    private static let check = #"""
    const origin = new URL(expected).origin;
    if (location.origin !== origin) return false;
    const endpoint = origin + '/api/status';
    const response = await fetch(endpoint, {
      mode: 'same-origin', credentials: 'same-origin', redirect: 'error',
      cache: 'no-store', signal: AbortSignal.timeout(5000)
    });
    if (response.status !== 200 || response.redirected || response.url !== endpoint) return false;
    const status = await response.json();
    return status?.platform === 'macos' && !status.authRequired && !status.error && status.ok !== false;
    """#

    func reset(_ capture: KeyCapture) {
        revision += 1
        capture.capsLockAvailable = false
    }

    func update(_ session: RemoteSession, capture: KeyCapture, showing: Bool, generation: Int) {
        guard showing != session.remoteShowing || generation != session.inputGeneration else { return }
        reset(capture)
        guard showing else { return }
        let request = revision
        session.webView.callAsyncJavaScript(Self.check, arguments: ["expected": session.origin.absoluteString],
                                            in: nil, in: .defaultClient) { [weak self, weak capture] result in
            guard self?.revision == request, case let .success(value) = result else { return }
            capture?.capsLockAvailable = value as? Bool == true
        }
    }
}
