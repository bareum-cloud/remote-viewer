// Bareum — 연결 화면의 머리에 서버 이름을, 로그인 양식에 앱 언어의 글을 보인다.
// 호스트의 글과 속성은 고치지 않는다. 격리된 환경에서 우리 노드와 스타일만 더하고, 모르는 구조면 원래 화면을 둔다.
import WebKit

enum HostCard {
    /// 규칙은 모두 우리 노드가 제자리에 있을 때만 맞는다. 호스트가 노드를 바꾸면 저절로 풀린다.
    /// 입력칸과 단추는 `display` 나 `visibility` 로 가리지 않는다. 그러면 양식을 알아보지 못한다.
    static var style: String {
        let brand = "#connection .connectionBrand:has(> img:first-child + span + #bareum-server-name:last-child)"
        let form = "#connection #authForm:has(> #bareum-login-help)"
        return """
        #bareum-server-name { display:none }
        \(brand) { max-width:100% }
        \(brand) > :is(img, span) { display:none !important }
        \(brand) > #bareum-server-name {
          display:block; min-width:0; overflow:hidden; text-overflow:ellipsis; white-space:nowrap;
          font-size:15px; line-height:1.4;
        }
        #connection:has(#authForm:not([hidden]) > #bareum-login-help) #connectionTitle { display:none !important }
        #bareum-login-help { margin-inline:auto }
        #bareum-login-help > strong { display:block; font-size:15.5px; font-weight:600; line-height:1.45 }
        \(form) #authToken::placeholder { color:transparent !important }
        \(form) #authSubmit { font-size:0 !important }
        \(form) #authSubmit::after { content:\(Strings.javascriptLiteral(Strings.connect)); font-size:13.5px }
        """
    }

    static let page = #"""
    function show() {
      const own = document.querySelectorAll('#bareum-server-name');
      if (own.length) {
        for (const node of own) if (node.textContent !== name) node.textContent = name;
        return;
      }
      const cards = document.querySelectorAll('#connection');
      const brands = document.querySelectorAll('#connection .connectionBrand');
      if (cards.length !== 1 || brands.length !== 1) return;
      const [brand] = brands, parts = [...brand.children];
      if (parts.length !== 2 || parts[0].tagName !== 'IMG' || parts[1].tagName !== 'SPAN') return;
      // 여섯 칸 화면은 로그인 중에 머리의 span 을 모두 숨긴다.
      const node = document.createElement('div');
      node.id = 'bareum-server-name';
      node.textContent = name;
      brand.append(node);
    }
    window.bareumServerName = value => { name = value; show(); };
    const sheet = document.createElement('style');
    sheet.textContent = style;
    document.documentElement.append(sheet);
    // 읽는 도중에 바꿔야 원래 머리가 먼저 그려지지 않는다. 다음 노드가 왔으면 머리를 다 읽은 것이다.
    const watch = new MutationObserver(() => {
      if (document.querySelector('#connection .connectionBrand')?.nextSibling) show();
    });
    watch.observe(document, {childList:true, subtree:true});
    window.addEventListener('DOMContentLoaded', () => { watch.disconnect(); show(); });
    """#

    static func install(_ content: WKUserContentController, serverName: String) {
        let script = """
        (() => {
        let name = \(Strings.javascriptLiteral(serverName));
        const style = \(Strings.javascriptLiteral(style));
        \(page)
        })();
        """
        content.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentStart,
                                           forMainFrameOnly: true, in: .defaultClient))
    }

    static func rename(_ webView: WKWebView, _ serverName: String) {
        webView.callAsyncJavaScript("window.bareumServerName?.(name)", arguments: ["name": serverName],
                                    in: nil, in: .defaultClient, completionHandler: nil)
    }

    /// 제목에는 줄여 넣는다. 이름이 길어도 입력칸과 단추가 화면 밖으로 밀리지 않는다.
    static func short(_ name: String, limit: Int = 24) -> String {
        guard name.count > limit else { return name }
        let head = limit * 2 / 3
        return name.prefix(head) + "…" + name.suffix(limit - head - 1)
    }
}
