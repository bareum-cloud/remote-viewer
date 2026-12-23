enum LoginHelp {
    static let editHandler = "trvEditServer"

    /// 로그인 상태 보고와 별도로 실행한다. 이름은 WebKit 인자로 받아 화면에 글자로만 넣는다.
    ///
    /// TailRemote(접속 코드)와 CokacRemote(암호)는 양식과 입력칸의 id 가 같다. 칸 이름을 접속 코드로 고정해 두는
    /// `data-i18n-placeholder` 는 TailRemote 에만 있다. 이 표시가 없으면 암호 칸으로 보고 건드리지 않는다.
    static let script = #"""
    const form = document.getElementById('authForm');
    const field = document.getElementById('authToken');
    if (!form || !form.contains(field)) return;
    if (field.getAttribute('data-i18n-placeholder') !== 'conn.authPlaceholder') return;

    let help = form.querySelector('#bareum-login-help');
    if (!help) {
      help = document.createElement('div');
      help.id = 'bareum-login-help';
      help.style.cssText = 'max-width:260px;color:inherit;word-break:keep-all;overflow-wrap:anywhere;font-size:13px;line-height:1.5';
      help.append(document.createElement('strong'));
      const detail = document.createElement('p');
      detail.style.margin = '4px 0 0';
      detail.style.whiteSpace = 'pre-line';
      detail.textContent = copy.detail;
      help.append(detail);
      const edit = document.createElement('button');
      edit.type = 'button';
      edit.textContent = copy.edit;
      edit.style.marginTop = '6px';
      edit.addEventListener('click', event => {
        if (!event.isTrusted) return;
        window.webkit.messageHandlers.trvEditServer.postMessage({});
      });
      help.append(edit);
      const notice = document.createElement('p');
      notice.style.margin = '4px 0 0';
      notice.setAttribute('role', 'alert');
      help.append(notice);
      form.prepend(help);
      const describedBy = (field.getAttribute('aria-describedby') || '').split(/\s+/).filter(Boolean);
      field.setAttribute('aria-describedby', [...new Set([...describedBy, help.id])].join(' '));

      // 스킴을 생략하면 HostAddress.parse 와 같이 7444 는 HTTP, 그 밖은 HTTPS 이며 기본 포트는 7443 이다.
      function readAddress(text) {
        try {
          const hasScheme = /^[a-z][a-z0-9+.-]*:\/\//i.test(text);
          const url = new URL(hasScheme ? text : 'https://' + text);
          if (!['http:', 'https:'].includes(url.protocol) || url.port === '0') return null;
          if (hasScheme) return url;

          // URL 이 생략하는 명시적 기본 포트(443, 80)도 찾아야 한다.
          const port = url.port || new URL('http://' + text).port || '7443';
          if (port === '7444') url.protocol = 'http:';
          url.port = port;
          return url;
        } catch { return null; }
      }
      function codeIn(url) {
        let code;
        try {
          const path = decodeURIComponent(url.pathname);
          if (/^\/t\//i.test(path)) code = path.slice(3).split('/').find(Boolean);
        } catch { return; }
        if (!code) {
          const tokens = [...url.searchParams].filter(([key]) => key.toLowerCase() === 'token');
          if (tokens.length === 1) code = tokens[0][1];
        }
        code = code?.trim();
        return /^[a-z0-9]+$/i.test(code ?? '') ? code : undefined;
      }
      function looksLikeAddress(text) {
        return /[/?#\\]|::|:\d|^\[|^[^\s.]+\.[^\s]+$/.test(text) ||
          text.toLowerCase() === location.hostname;
      }
      field.addEventListener('input', () => { notice.textContent = ''; });
      field.addEventListener('paste', event => {
        const text = event.clipboardData?.getData('text/plain').trim() ?? '';
        notice.textContent = '';
        let code = /^[a-z0-9]{6}(?:[a-z0-9]{26})?$/i.test(text) ? text : undefined;
        const addressCount = text.split(/\s+/).filter(looksLikeAddress).length;
        if (!code && addressCount > 0) {
          event.preventDefault();
          // URL 은 탭과 줄바꿈을 없애므로 주소를 읽기 전에 여러 주소가 섞였는지 본다.
          const multiple = addressCount > 1 ||
            (text.match(/:\/\//g) || []).length > 1;
          const url = !multiple && !/[\s\\]/.test(text) ? readAddress(text) : null;
          if (!multiple && (!url || url.origin !== location.origin)) {
            notice.textContent = copy.differentAddress;
            return;
          }
          code = url ? codeIn(url) : undefined;
          if (!code) {
            notice.textContent = copy.noCode;
            return;
          }
        }
        if (!code) return;
        event.preventDefault();
        field.value = code;
        field.dispatchEvent(new Event('input', { bubbles: true }));
      });
    }
    help.firstElementChild.textContent = copy.title;
    """#
}
