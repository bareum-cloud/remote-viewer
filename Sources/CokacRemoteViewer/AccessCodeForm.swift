// Bareum — 두 실행 환경에서 같은 양식만 인정한다. 암호나 잠금 해제 값은 읽지 않는다.
enum AccessCodeForm {
    static let shared = #"""
    function unique(id) {
      const nodes = document.querySelectorAll('#' + id);
      return nodes.length === 1 ? nodes[0] : null;
    }
    function visible(node) {
      return !!node && !node.closest('[hidden]') && node.getClientRects().length > 0 &&
        getComputedStyle(node).visibility === 'visible';
    }
    function locked() {
      return [...document.querySelectorAll('#unlockForm')].some(visible);
    }
    function identifyAccessForm(ticket) {
      const form = unique('authForm'), connection = unique('connection');
      if (window !== window.top || !form || !connection?.contains(form) || form.tagName !== 'FORM' ||
          !visible(form) || locked() || form.matches(':disabled') || form.hasAttribute('disabled') ||
          form.parentElement.closest('[inert]')) return;
      if (ticket ? (!form.inert || form.dataset.bareumTicket !== ticket) : form.inert) return;
      const fields = [...form.querySelectorAll('input')];
      const ids = ['authToken','authDigit2','authDigit3','authDigit4','authDigit5','authDigit6'];
      const belongs = node => visible(node) && node.form === form &&
        !node.readOnly && (!node.closest('[inert]') || node.closest('[inert]') === form);
      if (fields.some((f, i) => !ids[i] || f !== unique(ids[i]) || !belongs(f) || f.matches(':disabled'))) return;
      if ([...form.elements].some(e => e.tagName === 'INPUT' && !fields.includes(e))) return;
      const submits = [...form.elements].filter(e => e.type === 'submit' || e.type === 'image');
      const groups = form.querySelectorAll('.authCode');
      const pending = form.classList.contains('pending') || !!submits[0]?.matches(':disabled');
      if (fields.length === 1 && fields[0].type === 'password' && !groups.length &&
          fields[0].getAttribute('data-i18n-placeholder') === 'conn.authPlaceholder' &&
          !document.querySelector('[id^="authDigit"]') && submits.length === 1 &&
          submits[0] === unique('authSubmit') && belongs(submits[0])) return {form, fields, kind:'single', pending};
      if (fields.length === 6 && groups.length === 1 && !submits.length && !document.querySelector('#authSubmit') &&
          fields.every(f => groups[0].contains(f) && f.type === 'text' && f.autocomplete === 'one-time-code' &&
            !f.hasAttribute('data-i18n-placeholder'))) return {form, fields, kind:'six', pending};
    }
    function accessForm(ticket) {
      const box = identifyAccessForm(ticket);
      if (!box?.pending) return box;
    }
    """#

    static let page = #"""
    const doc = Array.from(crypto.getRandomValues(new Uint32Array(4))).join('-');
    let previous, serial = 0, held, retry, touched = false, composing = false, submission;
    function ready(box) {
      return box && typeof box.form.onsubmit === 'function' &&
        typeof unique('reconnect')?.onclick === 'function' &&
        (box.kind === 'single' || box.fields.every(f =>
          typeof f.oninput === 'function' && typeof f.onpaste === 'function'));
    }
    function same(a,b) {
      return a?.form === b?.form && a?.kind === b?.kind &&
        (!a || a.fields.every((field,i) => field === b.fields[i]));
    }
    function release() {
      if (!held) return;
      const {form} = held.box;
      delete form.dataset.bareumTicket;
      form.inert = false;
      held = null;
    }
    function inspect() {
      let box = accessForm(held?.ticket);
      if (held && (!same(held.box, box) || !ready(box) || !allowed() || leaving)) {
        const old = held.box;
        release();
        box = accessForm();
        if (same(old, box) && !leaving && !box.fields.includes(document.activeElement)) box.fields[0].focus();
      }
      if (!same(previous,box)) { previous = box; serial++; }
      clearTimeout(retry);
      if (box && !ready(box) && !leaving)
        retry = setTimeout(() => window.dispatchEvent(new Event('bareum-ready')), 200);
      const first = unique('authToken');
      const password = first?.type === 'password' && first.autocomplete === 'off' &&
        !first.hasAttribute('data-i18n-placeholder') && first.form === unique('authForm');
      return {doc, serial, locked:locked(), password, kind:box?.kind || '',
        ready:!!(ready(box) && allowed() && !touched && !leaving && box.fields.every(f => !f.value))};
    }
    function reserve(documentID, number, ticket) {
      const state = inspect(), box = previous;
      if (held || doc !== documentID || serial !== number || !state.ready || composing ||
          box.fields.some(f => f.value !== '')) return false;
      notice('');
      held = {box,ticket};
      box.form.dataset.bareumTicket = ticket;
      box.form.inert = true;
      return true;
    }
    function finish(ticket, outcome, message) {
      inspect();
      if (!held || held.ticket !== ticket) return;
      const {form,fields} = held.box;
      release();
      if (outcome === 'accepted') {
        form.hidden = true;
        const title = unique('connectionTitle');
        if (title) title.textContent = message;
        unique('reconnect').onclick();
      } else {
        const error = form.querySelector('#authError');
        if (message && error) { error.textContent = message; error.hidden = false; }
        if (!fields.includes(document.activeElement)) fields[0].focus();
      }
    }
    function countdown(documentID, message) {
      if (documentID === doc && !touched && !leaving && !held) notice(message);
    }
    window.bareumLogin = {inspect,reserve,finish,countdown};
    function cancel(event) { event.preventDefault(); event.stopImmediatePropagation(); }
    for (const name of ['beforeinput','input','compositionstart','compositionend','paste']) {
      window.addEventListener(name, event => {
        if (event.target?.form?.id !== 'authForm') return;
        if (held) return cancel(event);
        if (!touched) {
          touched = true;
          notice('');
          window.dispatchEvent(new Event('bareum-ready'));
        }
        if (name === 'compositionstart') composing = true;
        if (name === 'compositionend') composing = false;
        const box = identifyAccessForm();
        if (!box?.fields.includes(event.target)) return;
        if (name === 'paste' && (box.pending || authenticating || leaving)) return cancel(event);
        if (name === 'paste') pasteCode(event, box);
        if (name === 'input') notice('');
      }, true);
    }
    window.addEventListener('submit', event => {
      submission = null;
      if (event.target?.id !== 'authForm') return;
      if (leaving || held || !allowed()) return cancel(event);
      touched = true;
      const box = identifyAccessForm();
      if (box && box.form === event.target) {
        const current = submission = {event,kind:box.kind};
        setTimeout(() => { if (submission === current) submission = null; }, 0);
      }
    }, true);
    """#
}
