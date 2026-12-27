import WebKit

/// 입력 채널이 준비된 뒤 그 연결의 쿠키로 확인한다. 페이지의 fetch와 메시지 처리기를 쓰지 않는다.
final class BareumCapsHost {
    private var revision = 0

    private static let check = #"""
    const origin = new URL(expected).origin;
    if (location.origin !== origin) return null;
    const endpoint = origin + '/api/status';
    const response = await fetch(endpoint, {
      mode: 'same-origin', credentials: 'same-origin', redirect: 'error',
      cache: 'no-store', signal: AbortSignal.timeout(5000)
    });
    if (response.status !== 200 || response.redirected || response.url !== endpoint) return null;
    const status = await response.json();
    if (!status || status.authRequired || status.error || status.ok === false) return null;
    if (status.platform === 'windows') return false;
    return status.platform === 'macos' ? true : null;
    """#

    func reset(_ capture: KeyCapture) {
        revision += 1
        capture.retryCapsHost = nil
        capture.capsLockAvailable = false
    }

    func update(_ session: RemoteSession, capture: KeyCapture, showing: Bool, generation: Int) {
        guard showing != session.remoteShowing || generation != session.inputGeneration else { return }
        reset(capture)
        guard showing else { return }
        query(capture) { [weak session] finish in
            guard let session else { return }
            session.webView.callAsyncJavaScript(Self.check, arguments: ["expected": session.origin.absoluteString],
                                                in: nil, in: .defaultClient) { result in
                if case let .success(value) = result { finish(value as? Bool) }
                else { finish(nil) }
            }
        }
    }

    // 확인 실패만 다음 누름에 재시도한다. Windows로 확인됐거나 응답을 기다리는 중에는 다시 묻지 않는다.
    func query(_ capture: KeyCapture, check: @escaping (@escaping (Bool?) -> Void) -> Void) {
        capture.retryCapsHost = nil
        let request = revision
        check { [weak self, weak capture] mac in
            guard let self, self.revision == request, let capture else { return }
            if let mac {
                capture.capsLockAvailable = mac
            } else {
                capture.retryCapsHost = { [weak self, weak capture] in
                    if let capture { self?.query(capture, check: check) }
                }
            }
        }
    }
}
