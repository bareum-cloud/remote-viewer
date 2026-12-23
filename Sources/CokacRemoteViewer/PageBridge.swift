import WebKit

/// Messages from the viewer page. Held strongly by WKUserContentController, so it only
/// keeps a weak reference back to its session. 연결마다 하나씩 따로 있다.
final class PageBridge: NSObject, WKScriptMessageHandler, WKScriptMessageHandlerWithReply {
    static let stateHandler = "trvState"
    static let clipboardHandler = "trvClipboard"
    static let clipboardReadHandler = "trvClipboardRead"
    static let statsHandler = "trvStats"

    weak var owner: RemoteSession?

    init(owner: RemoteSession) {
        self.owner = owner
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let owner, owner.isHostPage(message.frameInfo), let body = message.body as? [String: Any] else { return }
        owner.receive(message.name, body)
    }

    /// The page asking for this Mac's clipboard text (see `clipboardScript`).
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        guard message.name == Self.clipboardReadHandler, let owner, owner.isHostPage(message.frameInfo) else {
            replyHandler(nil, "NotAllowedError")
            return
        }
        guard let text = owner.localClipboardText() else {
            replyHandler(nil, "NotAllowedError")
            return
        }
        replyHandler(text, nil)
    }

    /// 호스트는 연결 중, 실패, 재연결, 로그인 때 모두 #connection 을 보인다.
    /// 안내가 숨은 뒤에도 현재 영상과 실제 키 입력 채널이 준비될 때까지 기다린다.
    static let stateScript = """
    (function () {
      var last = null;
      function shown(el) { return !!el && !el.hidden; }
      function pictureReady() {
        var video = document.getElementById('screen');
        var track = video?.srcObject?.getVideoTracks?.()[0];
        return shown(document.getElementById('viewer')) &&
          document.getElementById('connection')?.hidden === true &&
          !!track && track.readyState === 'live' && !track.muted && video.videoWidth > 0 &&
          video.readyState >= 2 && !video.paused && window.trvInput?.open(track) === true;
      }
      window.trvPictureReady = pictureReady;
      function report() {
        var viewer = document.getElementById('viewer');
        var connection = document.getElementById('connection');
        var auth = document.getElementById('authForm');
        var login = shown(connection) && shown(auth);
        var connected = shown(viewer) && connection?.hidden === true;
        var remote = pictureReady();
        var generation = window.trvInput?.generation() ?? 0;
        var state = remote + ':' + login + ':' + connected + ':' + generation;
        if (state === last) return;
        last = state;
        try { window.webkit.messageHandlers.trvState.postMessage({ remote, login, connected, generation }); } catch (e) {}
      }
      window.addEventListener('trv-input-state', report);
      ['loadeddata', 'playing', 'pause', 'emptied', 'resize', 'error'].forEach(function (name) {
        document.getElementById('screen')?.addEventListener(name, report);
      });
      // Focus diagnostics for the password field. Never the typed text.
      function note(line) {
        try { window.webkit.messageHandlers.trvStats.postMessage({ line: 'login ' + line }); } catch (e) {}
      }
      function where() {
        var a = document.activeElement;
        return 'active=' + (a ? (a.id || a.tagName) : 'none') + ' hasFocus=' + document.hasFocus();
      }
      ['mousedown', 'click'].forEach(function (name) {
        window.addEventListener(name, function (e) {
          if (!e.target || e.target.id !== 'authToken') return;
          note(name + ' prevented=' + e.defaultPrevented + ' ' + where());
          if (name === 'mousedown') setTimeout(function () { note('after mousedown ' + where()); }, 100);
        });
      });
      ['focus', 'blur'].forEach(function (name) {
        document.addEventListener(name, function (e) {
          if (e.target && e.target.id === 'authToken') note(name + ' ' + where());
        }, true);
      });
      // The host page keeps a hidden text field for touch keyboards and resets its caret
      // whenever input is released, for example when this window loses focus. In WebKit,
      // setSelectionRange() on a field that is not focused moves focus to it, so after one
      // switch away the hidden field held the focus and took it back on every click: the
      // sign-in field could no longer be typed into. Leave the caret alone unless the
      // field really is the focused one.
      (function () {
        var field = document.getElementById('softKeyboard');
        if (!field || typeof field.setSelectionRange !== 'function') return;
        var original = field.setSelectionRange;
        field.setSelectionRange = function () {
          if (document.activeElement !== field) return;
          return original.apply(field, arguments);
        };
      })();
      report();
      new MutationObserver(report).observe(document.documentElement, {
        subtree: true, attributes: true, attributeFilter: ['hidden']
      });
    })();
    """

    /// 로그인 상태 보고와 별도로 실행한다. 이름은 WebKit 인자로 받아 화면에 글자로만 넣는다.
    static let loginHelpScript = #"""
    const form = document.getElementById('authForm');
    const field = document.getElementById('authToken');
    if (!form || !form.contains(field)) return;

    let help = form.querySelector('#bareum-login-help');
    if (!help) {
      help = document.createElement('div');
      help.id = 'bareum-login-help';
      help.style.cssText = 'max-width:260px;color:inherit;word-break:keep-all;overflow-wrap:anywhere;font-size:13px;line-height:1.5';
      help.append(document.createElement('strong'));
      const detail = document.createElement('p');
      detail.style.margin = '4px 0 0';
      detail.style.whiteSpace = 'pre-line';
      detail.textContent = '그 컴퓨터의 TailRemote 창에 나오는 주소 맨 끝 6자입니다.\n예) http://…:7444/t/○○○○○○\n주소를 통째로 붙여 넣어도 됩니다.\n보통 처음 한 번만 넣으면 됩니다.';
      help.append(detail);
      form.prepend(help);
      const describedBy = (field.getAttribute('aria-describedby') || '').split(/\s+/).filter(Boolean);
      field.setAttribute('aria-describedby', [...new Set([...describedBy, help.id])].join(' '));

      function pastedCode(text) {
        if (/^[a-z0-9]{6}$/i.test(text)) return text;
        let code;
        try {
          const url = new URL(text.includes('://') ? text : 'https://' + text);
          if (!['http:', 'https:'].includes(url.protocol) || url.port === '0') return;
          const path = decodeURIComponent(url.pathname);
          if (/^\/t\//i.test(path)) code = path.slice(3).split('/').find(Boolean);
          code ??= [...url.searchParams].find(([key]) => key.toLowerCase() === 'token')?.[1];
        } catch { return; }
        code = code?.trim();
        return /^[a-z0-9]+$/i.test(code ?? '') ? code : undefined;
      }
      field.addEventListener('paste', event => {
        const code = pastedCode(event.clipboardData?.getData('text/plain').trim() ?? '');
        if (!code) return;
        event.preventDefault();
        field.value = code;
        field.dispatchEvent(new Event('input', { bubbles: true }));
      });
    }
    help.firstElementChild.textContent = '「' + serverName + '」의 접속 코드 6자를 넣어 주세요';
    """#

    static let connectionHelpScript = #"""
    (() => {
      const connection = document.getElementById('connection');
      const card = connection?.querySelector('.connectionCard');
      if (!card) return;
      const auth = document.getElementById('authForm');
      const updateButton = document.getElementById('updateButton');
      let installing = updateButton?.dataset.state === 'installing';
      let timer = null, help;
      function waiting() {
        // 호스트는 영상이 재생되면 카드를 닫는다. 재연결 때는 이전 영상이 남을 수 있다.
        return !installing && !connection.hidden && (!auth || auth.hidden) &&
          !connection.classList.contains('failed');
      }
      function update(changes = []) {
        if (changes.some(change => change.target === updateButton)) {
          installing = updateButton.dataset.state === 'installing';
        }
        // 설치 대기가 시간 초과로 끝나도 호스트 버튼에는 이전 상태가 남는다.
        if (connection.classList.contains('failed')) installing = false;
        if (!waiting()) {
          clearTimeout(timer);
          timer = null;
          if (help) help.hidden = true;
          return;
        }
        if (timer !== null || (help && !help.hidden)) return;
        timer = setTimeout(() => {
          timer = null;
          if (!waiting()) return;
          if (!help) {
            help = document.createElement('p');
            help.id = 'bareum-connection-help';
            help.style.cssText = 'max-width:260px;color:inherit;word-break:keep-all;margin:0;font-size:13px;line-height:1.5';
            help.textContent = '연결이 오래 걸립니다. 시스템 설정 → 개인정보 보호 및 보안 → 로컬 네트워크에서 허용을 확인하고 새로고침을 눌러 보세요.';
            card.append(help);
          }
          help.hidden = false;
          window.trvLogConnectionWait?.();
        }, 15000);
      }
      const observer = new MutationObserver(update);
      observer.observe(connection, {attributeFilter: ['hidden', 'class']});
      if (auth) observer.observe(auth, {attributeFilter: ['hidden']});
      if (updateButton) observer.observe(updateButton, {attributeFilter: ['data-state']});
      update();
    })();
    """#

    /// Focuses the password field and reports what the page thinks about focus.
    static let focusLoginScript = """
    (function () {
      var f = document.getElementById('authToken');
      if (!f) return 'no field';
      f.focus();
      var a = document.activeElement, style = getComputedStyle(f);
      return 'active=' + (a ? (a.id || a.tagName) : 'none') + ' hasFocus=' + document.hasFocus() +
        ' disabled=' + f.disabled + ' readOnly=' + f.readOnly + ' inert=' + !!f.closest('[inert]') +
        ' userSelect=' + style.webkitUserSelect + ' pointerEvents=' + style.pointerEvents;
    })()
    """

    /// 접속 코드를 양식에 한 번 대신 넣는다. 코드는 스크립트 글자가 아니라 인자(`code`)로 간다.
    static let submitCodeScript = """
    var f = document.getElementById('authToken'), form = document.getElementById('authForm');
    if (!f || !form) return false;
    f.value = code;
    form.requestSubmit();
    return true;
    """

    /// Takes focus off the password field once the sign-in form is gone.
    static let blurLoginScript = """
    (function () {
      var f = document.getElementById('authToken');
      if (f && document.activeElement === f) f.blur();
    })()
    """

    /// Routes the page's clipboard access through the app instead of WebKit.
    ///
    /// Writing: keys reach the page as synthetic events, which WebKit does not count as a
    /// user gesture, so `writeText` would be refused.
    ///
    /// Reading: when the host's clipboard changes, the page reads this Mac's clipboard to
    /// compare. WebKit answers a scripted read by showing a small "Paste" button and
    /// blocking the whole page until it is clicked: the picture and the page's timers
    /// stop while decoding carries on, and with every key going to the host the button
    /// cannot be dismissed from the keyboard. So `readText` asks the app, and `read` is
    /// removed so the page falls back to `readText`. Pasting with Cmd+V is unaffected; it
    /// is a real paste event that carries images and files.
    static let clipboardScript = """
    (function () {
      var handlers = window.webkit && window.webkit.messageHandlers;
      if (!handlers || !handlers.trvClipboard) return;
      var writeText = function (text) {
        handlers.trvClipboard.postMessage({ text: String(text) });
        return Promise.resolve();
      };
      var readText = function () {
        if (!handlers.trvClipboardRead) return Promise.reject(new DOMException('Clipboard read is not available', 'NotAllowedError'));
        return handlers.trvClipboardRead.postMessage({}).then(function (text) {
          return typeof text === 'string' ? text : '';
        });
      };
      try {
        if (navigator.clipboard) {
          Object.defineProperty(navigator.clipboard, 'writeText', { value: writeText, configurable: true });
          Object.defineProperty(navigator.clipboard, 'readText', { value: readText, configurable: true });
          Object.defineProperty(navigator.clipboard, 'read', { value: undefined, configurable: true });
        } else {
          Object.defineProperty(navigator, 'clipboard', { value: { writeText: writeText, readText: readText }, configurable: true });
        }
      } catch (e) {}
    })();
    """
}
