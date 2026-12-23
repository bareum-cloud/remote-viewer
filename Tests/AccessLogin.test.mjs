import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';

const source = name => readFileSync(new URL('../Sources/CokacRemoteViewer/' + name + '.swift', import.meta.url), 'utf8');
const observe = source('AccessLogin').split('#"""')[1].split('"""#')[0];
const enter = source('PageBridge').split('let submitCodeScript = """')[1].split('"""')[0];

function fixture(password = false, base) {
  const location = new URL('https://example.org/');
  const window = new EventTarget();
  const posted = [], requests = [];
  window.webkit = {messageHandlers:{bareumAuth:{postMessage: data => posted.push(data)}}};
  window.fetch = (url, options) => new Promise((resolve, reject) => requests.push({
    url: new URL(url, base ?? location.href).href,
    mode: options.mode,
    redirect: options.redirect,
    done: (status, redirected = false) => resolve({status, redirected, url:location.origin + '/api/auth'}),
    fail: () => reject(new TypeError())
  }));
  const form = {requestSubmit: () => {
    const event = new Event('submit');
    Object.defineProperty(event, 'target', {value:form});
    Object.defineProperty(event, "eventPhase", {value:Event.AT_TARGET});
    window.dispatchEvent(event);
  }};
  let reads = 0, writes = 0, text = '';
  const field = {
    form, getAttribute: () => password ? null : 'conn.authPlaceholder',
    get value() { reads++; return text; },
    set value(value) { writes++; text = value; }
  };
  const document = {baseURI:base ?? location.href, getElementById: id => id === 'authToken' ? field : form};
  const context = vm.createContext({window, document, location, URL, Event, setTimeout});
  vm.runInContext(observe, context);
  window.addEventListener('submit', () => window.fetch('/api/auth', {method:'POST'}).catch(() => {}));
  return {field, form, requests, posted, counts: () => [reads,writes],
    fill: vm.runInContext('(code, expected = location.href) => {' + enter + '}', context)};
}

test('password and different origin never receive or supply an access code', () => {
  const page = fixture(true);
  assert.equal(page.fill('sample'), false);
  page.form.requestSubmit();
  assert.deepEqual(page.counts(), [0,0]);
  const other = fixture();
  assert.equal(other.fill('sample', 'https://example.org:444'), false);
  assert.deepEqual(other.counts(), [0,0]);
});

test('the authentication request stays on the registered origin and forbids redirects', () => {
  const page = fixture();
  assert.ok(page.fill('sample'));
  assert.equal(page.requests.length, 1);
  const [{url, mode, redirect}] = page.requests;
  assert.deepEqual({url, mode, redirect}, {
    url: 'https://example.org/api/auth', mode: 'same-origin', redirect: 'error',
  });
  const otherBase = fixture(false, 'https://example.net/');
  assert.equal(otherBase.fill('sample'), false);
  assert.deepEqual(otherBase.counts(), [0,0]);
  assert.equal(otherBase.requests.length, 0);
});

test('out-of-order results keep their submit origin and unknown results do nothing', async () => {
  const page = fixture();
  assert.ok(page.fill('auto'));
  page.field.value = 'manual';
  for (let n = 0; n < 6; n++) page.form.requestSubmit();
  page.requests[1].done(200);
  page.requests[0].done(401);
  page.requests[2].done(429);
  page.requests[3].done(401, true);
  page.requests[4].fail();
  page.requests[5].done(503);
  await new Promise(resolve => setImmediate(resolve));
  assert.deepEqual(page.posted.map(x => [x.status,x.automatic]), [[200,false],[401,true]]);
  assert.ok(page.posted[0].code === 'manual' && page.posted[1].code === 'auto');
});
