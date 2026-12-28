import Foundation

enum LogoutResult {
    case closed, unknown, absent
}

/// 페이지가 만든 세션 번호만 받아 둔다. 주소와 쿠키는 앱에서 연결별로 정한다.
final class SessionLogout: NSObject, URLSessionTaskDelegate {
    static let observe = #"""
      // Bareum — 인증과 세션 정리를 같은 fetch에서 추적한다.
      const fetch = window.fetch.bind(window), ids = new Set(), pending = new Set();
      let leaving = false, uncertain = false, opened = false;
      let authenticating = 0;
      function track(work) {
        pending.add(work);
        work.finally(() => pending.delete(work));
      }
      window.fetch = function(url, options) {
        const offer = url === '/api/offer' && options?.method === 'POST';
        let target;
        try { target = authTarget(url, options); } catch { return Promise.reject(new TypeError()); }
        if (target) {
          authenticating++;
          const work = authenticate(target, url, options).finally(() => authenticating--);
          track(work.then(() => {}, () => {}));
          return work;
        }
        const retiring = options?.method === 'DELETE' && typeof url === 'string' &&
                         /^\/api\/sessions\/[a-zA-Z0-9_-]+$/.test(url);
        const id = retiring && url.split('/').pop();
        // 앱이 맡은 번호에 한해서만 pagehide 의 중복 요청을 생략한다.
        if (leaving && (offer || (retiring && ids.has(id))))
          return Promise.reject(new DOMException('Leaving', 'AbortError'));
        const response = fetch(url, options);
        if (offer) track(response.then(async r => {
          if (!r.ok) return;
          if (r.redirected || r.url !== location.origin + '/api/offer') { uncertain = true; return; }
          const {sessionID} = await r.clone().json();
          if (typeof sessionID === 'string' && /^[a-zA-Z0-9_-]{1,128}$/.test(sessionID)) {
            ids.add(sessionID);
            opened = true;
            window.webkit?.messageHandlers?.trvState?.postMessage({sessionOpened: true});
          } else uncertain = true;
        }).catch(() => { uncertain = true; }));
        if (retiring) response.then(r => { if (r.ok && !r.redirected) ids.delete(id); }, () => {});
        return response;
      };
      window.bareumLeave = async () => {
        leaving = true;
        release();
        clearTimeout(retry);
        await Promise.all([...pending]);
        return {ids: [...ids], uncertain, opened};
      };
    """#

    // 리디렉트에는 쿠키도 삭제 요청도 넘기지 않는다.
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    static func send(ids: [String], origin: URL, cookies: [HTTPCookie], completion: @escaping (LogoutResult) -> Void) -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.urlCredentialStorage = nil
        config.urlCache = nil
        let client = URLSession(configuration: config, delegate: SessionLogout(), delegateQueue: .main)
        let group = DispatchGroup()
        var result = LogoutResult.absent
        let host = HostAddress(origin: origin, code: nil).host
        let matching = cookies.filter {
            HostDefaults.matches($0, host: host) && (!$0.isSecure || origin.scheme == "https") && $0.path == "/"
        }
        let headers = HTTPCookie.requestHeaderFields(with: matching)
        for id in ids {
            let url = origin.appendingPathComponent("api/sessions").appendingPathComponent(id)
            var request = URLRequest(url: url)
            request.httpMethod = "DELETE"
            request.httpShouldHandleCookies = false
            request.allHTTPHeaderFields = headers
            request.setValue(String(origin.absoluteString.dropLast()), forHTTPHeaderField: "Origin")
            group.enter()
            client.dataTask(with: request) { _, response, error in
                // 하나라도 확인하지 못하면 다른 번호의 성공으로 덮지 않는다.
                let status = (response as? HTTPURLResponse)?.statusCode
                switch error == nil ? status : nil {
                case 200: if result != .unknown { result = .closed }
                case 401, 404: break // 뷰어에서 세션 없음으로 취급한다.
                default: result = .unknown
                }
                group.leave()
            }.resume()
        }
        group.notify(queue: .main) { completion(result) }
        return client
    }
}
