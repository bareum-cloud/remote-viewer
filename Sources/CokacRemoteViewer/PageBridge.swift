import WebKit

/// Messages from the viewer page. Held strongly by WKUserContentController, so it only
/// keeps a weak reference back to its session. 연결마다 하나씩 따로 있다.
final class PageBridge: NSObject, WKScriptMessageHandler, WKScriptMessageHandlerWithReply {
    static let stateHandler = "trvState"
    static let clipboardHandler = "trvClipboard"
    static let clipboardReadHandler = "trvClipboardRead"
    static let statsHandler = "trvStats"
    static let externalLinkHandler = "bareumExternalLink" // Bareum

    weak var owner: RemoteSession?

    init(owner: RemoteSession) {
        self.owner = owner
    }

    // 페이지와 분리된 곳에서 사람이 누른 링크만 주소를 넘긴다.
    static let externalLinkScript = """
    (() => {
      window.addEventListener('click', event => {
        if (!event.isTrusted || event.defaultPrevented) return;
        const link = event.composedPath().find(node => node instanceof HTMLAnchorElement);
        if (!link?.hasAttribute('href') || link.hasAttribute('download')) return;
        let url;
        try { url = new URL(link.href); } catch { return; }
        if (url.origin === location.origin || !['http:', 'https:'].includes(url.protocol)) return;
        event.preventDefault();
        event.stopImmediatePropagation();
        window.webkit.messageHandlers.bareumExternalLink.postMessage({ url: url.href });
      }, {capture:true, passive:false});
    })();
    """

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let owner, owner.isHostPage(message.frameInfo), let body = message.body as? [String: Any] else { return }
        owner.receive(message.name, body)
    }

    /// The page asking for this Mac's clipboard text (see `clipboardScript`).
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        // Bareum — 응답형 처리기에서 번호를 발급하고 완료를 확인한 뒤 페이지를 놓는다.
        if message.name == AccessLogin.handler, let owner, owner.isHostPage(message.frameInfo),
           let body = message.body as? [String: Any] {
            replyHandler(owner.receiveLogin(body), nil)
            return
        }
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
        var connectionShowing = shown(connection); // Bareum
        var login = connectionShowing && shown(auth);
        var connected = shown(viewer) && connection?.hidden === true;
        var remote = pictureReady();
        var generation = window.trvInput?.generation() ?? 0;
        var state = remote + ':' + login + ':' + connected + ':' + connectionShowing + ':' + generation;
        const access = window.bareumLogin?.inspect() || {}; // Bareum
        state += JSON.stringify(access);
        if (state === last) return;
        last = state;
        try { window.webkit.messageHandlers.trvState.postMessage({ remote, login, connected, connectionShowing, generation, access }); } catch (e) {}
      }
      for (const name of ['trv-input-state','DOMContentLoaded','load','bareum-ready'])
        window.addEventListener(name, report);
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
        subtree: true, attributes: true, childList:true, attributeFilter: [
          'hidden','disabled','readonly','inert','class','style','type','autocomplete','id','data-i18n-placeholder','href'
        ]
      });
    })();
    """

    /// Focuses the password field and reports what the page thinks about focus.
    static let focusLoginScript = """
    (function () {
      var f = document.getElementById('authToken');
      if (!f || f.form?.hidden || f.disabled || f.readOnly || f.closest('[hidden],[inert]') ||
          f.form?.contains(document.activeElement) || window.bareumLogin?.inspect().locked) return 'unchanged';
      f.focus();
      var a = document.activeElement, style = getComputedStyle(f);
      return 'active=' + (a ? (a.id || a.tagName) : 'none') + ' hasFocus=' + document.hasFocus() +
        ' disabled=' + f.disabled + ' readOnly=' + f.readOnly + ' inert=' + !!f.closest('[inert]') +
        ' userSelect=' + style.webkitUserSelect + ' pointerEvents=' + style.pointerEvents;
    })()
    """

    /// Takes focus off the password field once the sign-in form is gone.
    static let blurLoginScript = """
    (function () {
      var f = document.activeElement; // Bareum
      if (f?.form?.id === 'authForm') f.blur();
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
