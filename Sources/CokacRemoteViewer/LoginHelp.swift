// Bareum — 안내와 편집 단추는 격리된 환경에 둔다. 붙여넣기는 호스트 처리기보다 먼저 검사한다.
enum LoginHelp {
    static let editHandler = "trvEditServer"
    static var script: String { AccessCodeForm.shared + "\n" + help }
    static let help = #"""
    const box = accessForm();
    if (!box) return;
    const {form, fields} = box;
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
    }
    help.firstElementChild.textContent = copy.title;
    for (const field of fields) {
      const describedBy = (field.getAttribute('aria-describedby') || '').split(/\s+/).filter(Boolean);
      field.setAttribute('aria-describedby', [...new Set([...describedBy, help.id])].join(' '));
    }
    """#

    static let paste = #"""
    function readAddress(text) {
      try {
        const hasScheme = /^[a-z][a-z0-9+.-]*:\/\//i.test(text);
        const url = new URL(hasScheme ? text : 'https://' + text);
        if (!['http:', 'https:'].includes(url.protocol) || url.port === '0') return null;
        if (hasScheme) return url;

        // URL 이 생략하는 명시적 기본 포트(443, 80)도 찾아야 한다.
        const port = url.port || new URL('http://' + text).port || String(remotePort);
        if (lanPorts.includes(Number(port))) url.protocol = 'http:';
        url.port = port;
        return url;
      } catch { return null; }
    }
    function codeIn(url) {
      try {
        const path = decodeURIComponent(url.pathname);
        const tokens = [...url.searchParams].filter(([key]) => key.toLowerCase() === 'token');
        let code;
        if (/\/t\//i.test(path)) {
          if (!tokens.length) code = /^\/t\/([a-z0-9]+)\/?$/i.exec(path)?.[1];
        } else if (tokens.length === 1) code = tokens[0][1];
        if (code && new RegExp('\#(AccessLink.codePattern)', 'i').exec(code)?.[0] === code) return code;
      } catch {}
    }
    function notice(text) {
      const node = unique('bareum-login-help')?.lastElementChild;
      if (node && node.textContent !== text) node.textContent = text;
    }
    function pasteCode(event, box) {
      const text = event.clipboardData?.getData('text/plain').trim() ?? '';
      const {form,fields,kind} = box;
      const address = /[/?#\\]|::|:\d|^\[|\S\.\S/.test(text) || text.toLowerCase() === location.hostname;
      const six = kind === 'six';
      const legacy = /^[a-f0-9]{7,}$/i;
      notice('');
      if (!address && six && allowed() && !leaving) {
        // 짧은 부분 입력은 현재 칸부터, 완전한 입력은 첫 칸부터 호스트가 처리한다.
        const compact = text.replace(/[\s-]/g,'');
        if (legacy.test(text) || (compact.length <= 6 &&
            (compact.length === 6 || compact.length <= 6-fields.indexOf(event.target)))) return;
      }
      if (!address && !six && !/^[a-z0-9]{6}(?:[a-z0-9]{26})?$/i.test(text)) return;
      cancel(event);
      if (!allowed() || leaving) return notice(differentAddress);
      if (composing || event.isComposing || !ready(box)) return notice(noCode);
      let code = text;
      if (address) {
        if (text.split(/\s+/).filter(part => /[./]/.test(part)).length > 1 ||
            (text.match(/:\/\//g) || []).length > 1) return notice(noCode);
        const url = !/[\s\\]/.test(text) && readAddress(text);
        if (!url || url.origin !== origin || url.username || url.password) return notice(differentAddress);
        code = codeIn(url);
        if (!code) return notice(noCode);
      }
      if (six && !address) return notice(noCode);
      const previousValues = fields.map(f => f.value);
      let submitted = false;
      const mark = () => { submitted = true; };
      form.addEventListener('submit', mark, true);
      try {
        fields[0].value = code;
        fields[0].dispatchEvent(new Event('input', {bubbles:true}));
        if (!six) form.requestSubmit();
      } finally {
        form.removeEventListener('submit', mark, true);
        if (!submitted) {
          fields.forEach((f,i) => f.value = previousValues[i]);
          notice(noCode);
        }
      }
    }
    """#
}
