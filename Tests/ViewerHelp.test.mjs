import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';

const source = readFileSync(new URL('../Sources/CokacRemoteViewer/PageBridge.swift', import.meta.url), 'utf8');
const script = name => source.split(`static let ${name} = #"""`)[1].split('"""#')[0];

test('pasted codes and the shared address examples replace the entire field synchronously', () => {
  const field = new EventTarget();
  field.getAttribute = () => 'host-description';
  field.setAttribute = (_, value) => assert.equal(value, 'host-description bareum-login-help');
  const help = { style: {}, append(child) { this.firstElementChild ??= child; } };
  const form = {
    contains: node => node === field,
    querySelector: () => form.help,
    prepend: el => { form.help = el; }
  };
  const document = {
    getElementById: id => ({authForm: form, authToken: field})[id],
    createElement: tag => tag === 'div' ? help : {style: {}}
  };
  const examples = JSON.parse(readFileSync(new URL('./ViewerHelpAddresses.json', import.meta.url), 'utf8'));
  const install = vm.runInNewContext(`serverName => { ${script('loginHelpScript')} }`, {document, Event, URL});
  install('첫 이름');
  install('바꾼 이름');
  assert.equal(help.firstElementChild.textContent, '「바꾼 이름」의 접속 코드 6자를 넣어 주세요');
  let edits = 0;
  field.addEventListener('input', () => edits++);
  for (const [text, expected] of [...examples, ['  a9B3c7\n', 'a9B3c7'], ['bad code', null],
    ['http://example.test/t/a9B-3c7', null], ['http://example.test/?token=a9B+3c7', null]]) {
    field.value = 'previous';
    edits = 0;
    const event = new Event('paste', {cancelable: true});
    event.clipboardData = {getData: () => text};
    field.dispatchEvent(event);
    assert.equal(event.defaultPrevented, expected !== null, text);
    assert.equal(field.value, expected ?? 'previous', text);
    assert.equal(edits, expected === null ? 0 : 1, text);
  }
});

function connectionPage({loginForm = true} = {}) {
  const auth = {hidden: false};
  const video = Object.assign(new EventTarget(), {readyState: 0, videoWidth: 0});
  const card = {append: help => { card.help = help; }};
  const connection = {hidden: false, classList: new Set(), querySelector: () => card};
  connection.classList.contains = name => connection.classList.has(name);
  const document = {
    getElementById: id => ({connection, authForm: loginForm ? auth : null, screen: video})[id],
    createElement: () => ({style: {}})
  };
  let now = 0, nextID = 0, update = () => {}, logs = 0;
  const timers = new Map();
  const observed = new Map();
  vm.runInNewContext(script('connectionHelpScript'), {
    document, window: {trvLogConnectionWait: () => logs++},
    MutationObserver: class {
      constructor(callback) { update = callback; }
      observe(target, options) { observed.set(target, options); }
    },
    setTimeout(callback, delay) { timers.set(++nextID, {callback, at: now + delay}); return nextID; },
    clearTimeout(id) { timers.delete(id); }
  });
  function advance(ms) {
    now += ms;
    for (const [id, {callback, at}] of timers) {
      if (at > now) continue;
      timers.delete(id);
      callback();
    }
  }
  return {auth, video, card, connection, update, advance, observed, logs: () => logs};
}

test('the 15-second wait begins when the login form hides and ends at the first frame', () => {
  const page = connectionPage();
  page.advance(60000);
  assert.equal(page.card.help, undefined);
  page.auth.hidden = true;
  page.update();
  page.advance(14999);
  assert.equal(page.card.help, undefined);
  page.advance(1);
  assert.equal(page.card.help.hidden, false);
  assert.match(page.card.help.textContent, /시스템 설정 → 개인정보 보호 및 보안 → 로컬 네트워크/);
  assert.equal(page.logs(), 1);
  page.video.readyState = 2;
  page.video.videoWidth = 1280;
  page.video.dispatchEvent(new Event('loadeddata'));
  assert.equal(page.card.help.hidden, true);
  page.advance(15000);
  assert.equal(page.logs(), 1);
});

test('host errors and questions cancel the wait and hide an existing hint', () => {
  const page = connectionPage();
  page.auth.hidden = true;
  page.update();
  page.advance(10000);
  page.connection.classList.add('failed');
  page.update();
  page.advance(20000);
  assert.equal(page.card.help, undefined);
  page.connection.classList.delete('failed');
  page.update();
  page.advance(15000);
  assert.equal(page.card.help.hidden, false);
  assert.equal(page.observed.get(page.connection)?.subtree, undefined, '안내 자체의 변경은 감시하지 않는다');
  assert.ok(page.observed.get(page.auth)?.attributeFilter.includes('hidden'));
  page.auth.hidden = false;
  page.update();
  assert.equal(page.card.help.hidden, true);
  page.advance(15000);
  assert.equal(page.logs(), 1);
});

test('the initial connection also waits 15 seconds when no login form is present', () => {
  const page = connectionPage({loginForm: false});
  page.advance(14999);
  assert.equal(page.card.help, undefined);
  page.advance(1);
  assert.equal(page.card.help.hidden, false);
  page.connection.hidden = true;
  page.update();
  assert.equal(page.card.help.hidden, true);
});
