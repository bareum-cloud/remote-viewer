import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';

import { fixture, script } from './AccessFixture.mjs';
const examples = JSON.parse(readFileSync(new URL('./ViewerHelpAddresses.json', import.meta.url), 'utf8'));

// 두 호스트의 공개 소스에 있는 입력칸 속성. 양식과 입력칸의 id 는 둘이 같다.
const codeField = {'data-i18n-placeholder': 'conn.authPlaceholder', autocomplete: 'current-password'};
const differentAddress = '지금 연결한 주소와 달라서 넣지 않았습니다. 접속 코드만 넣어 주세요.';
const noCode = '주소에서 접속 코드를 하나로 확인할 수 없어 넣지 않았습니다. 접속 코드만 넣어 주세요.';
const passwordField = {autocomplete: 'off', placeholder: '비밀번호'};

function login(attributes, origin = 'http://192.0.2.7:7444/') {
  const values = {...attributes};
  const {window,fields,form,document,context,ids} = fixture({origin, password:!values['data-i18n-placeholder']});
  const field = Object.assign(fields[0], {
    value:'previous',
    getAttribute: name => values[name] ?? null,
    setAttribute: (name, value) => { values[name] = value; }
  });
  form.querySelector = () => form.help;
  form.prepend = el => { form.help = ids[el.id] = el; };
  form.requestSubmit = () => form.dispatchEvent(new Event('submit'));
  let editsRequested = 0;
  document.createElement = () => {
    const children = [];
    return {
      style: {}, children, textContent: '',
      setAttribute() {},
      addEventListener(name, cb) { this[name] = cb; },
      append: child => children.push(child),
      get firstElementChild() { return children[0]; },
      get lastElementChild() { return children.at(-1); }
    };
  };
  window.webkit.messageHandlers.trvEditServer = {postMessage: () => editsRequested++};
  Object.assign(context,{differentAddress,noCode});
  const run = vm.runInContext('copy => {' + script('AccessCodeForm','shared') + script('LoginHelp','help') + '}',context);
  const install = name => run({title: `「${name}」의 접속 코드를 넣어 주세요`, detail: '서버 수정 안내',
                               edit: '서버 수정', differentAddress, noCode});
  let edits = 0;
  field.addEventListener('input', () => edits++);
  function paste(text) {
    field.value = 'previous';
    edits = 0;
    const event = new Event('paste', {cancelable: true});
    event.clipboardData = {getData: () => text};
    Object.defineProperty(event, 'target', {value:field});
    window.dispatchEvent(event);
    return {prevented: event.defaultPrevented, value: field.value, edits, message: form.help?.lastElementChild.textContent};
  }
  return {install, paste, form, values, editsRequested: () => editsRequested};
}

test('a code field gets one hint that follows the server name', () => {
  const page = login({...codeField, 'aria-describedby': 'host-description'});
  page.install('첫 이름');
  page.install('바꾼 이름');
  assert.equal(page.form.help.firstElementChild.textContent, '「바꾼 이름」의 접속 코드를 넣어 주세요');
  assert.equal(page.values['aria-describedby'], 'host-description bareum-login-help');
  const button = page.form.help.children[2];
  assert.equal(button.type, 'button');
  assert.equal(button.textContent, '서버 수정');
  button.click({isTrusted: false});
  assert.equal(page.editsRequested(), 0);
  button.click({isTrusted: true});
  assert.equal(page.editsRequested(), 1);
});

test('a password field or an unknown field gets no hint and keeps every paste as it is', () => {
  for (const attributes of [passwordField, {autocomplete: 'current-password', placeholder: 'Access token'}, {}]) {
    const page = login(attributes);
    page.install('서버');
    assert.equal(page.form.help, undefined);
    assert.equal(page.values['aria-describedby'], undefined);
    for (const text of ['Ab4c90', 'abc/t/Secret99', 'x?token=abc', 'http://192.0.2.7:7444/t/Ab4c90', 'http://other.example/t/Ab4c90']) {
      const result = page.paste(text);
      assert.equal(result.prevented, false, text);
      assert.equal(result.value, 'previous', text);
    }
  }
});

test('the web form requires one code even when the address bar gives the path priority', () => {
  for (const [text, code, origin] of examples) {
    const page = login(codeField, origin ?? undefined);
    page.install('서버');
    const result = page.paste(text);
    const webCode = /\/t\/[^?]+\?token=/i.test(text) ? null : code;
    assert.ok(result.value === (webCode ?? 'previous'));
    assert.equal(result.edits, webCode ? 1 : 0);
    assert.equal(result.prevented, true);
    assert.equal(result.message, webCode ? '' : origin ? noCode : differentAddress);
  }
});

test('a bare code is pasted whole and other text is left to the page', () => {
  const page = login(codeField);
  page.install('서버');
  assert.equal(page.paste('  a9B3c7\n').value, 'a9B3c7');
  for (const text of ['bad code', 'arbitrary']) {
    assert.deepEqual(page.paste(text), {prevented: false, value: 'previous', edits: 0, message: ''});
  }
  const legacy = 'a'.repeat(32);
  assert.equal(page.paste(' ' + legacy + ' ').value === legacy, true);
});

test('addresses without a single usable code leave the field untouched', () => {
  const page = login(codeField);
  page.install('서버');
  const address = 'http://192.0.2.7:7444';
  const path = '/t/' + 'a'.repeat(6);
  for (const text of [
    '192.0.2.7:7444', address + '/t/invalid-code', address + '/?token=invalid+code',
    address + '/t/A', address + '/t/AB4C9U', address + '/?token=AB4C900',
    address + '/?token=first&token=second',
    address + path + path, address + path + '?token=second',
    address + path + '\n' + 'http://other.example:7444' + path,
    address + path + ' ' + address + path,
    'viewer.example other.example',
  ]) {
    assert.deepEqual(page.paste(text), {prevented: true, value: 'previous', edits: 0, message: noCode});
  }
});

test('an address with a different scheme, host, or port fills nothing', () => {
  for (const [origin, text] of [
    ['http://192.0.2.7:7444/', 'http://192.0.2.8:7444/t/Ab4c90'],
    ['http://192.0.2.7:7444/', 'https://192.0.2.7:7444/t/' + 'a'.repeat(6)],
    ['https://192.0.2.7:7444/', '192.0.2.7:7444/t/' + 'a'.repeat(6)],
    ['http://192.0.2.7/', '192.0.2.7:80/t/' + 'a'.repeat(6)],
    ['http://192.0.2.7:7444/', 'http://192.0.2.7:7445/t/Ab4c90'],
    ['http://192.0.2.7:7444/', 'http://192.0.2.7/t/Ab4c90'],
    ['http://192.0.2.7:7444/', '192.0.2.7/t/Ab4c90'],
    ['http://192.0.2.7:7444/', 'http://192.0.2.7:7444@192.0.2.8/t/Ab4c90'],
    ['http://192.0.2.7:7444/', 'http://192.0.2.8:7444/t/a9B-3c7'],
    ['http://192.0.2.7:7444/', '주소: http://192.0.2.8:7444/t/Ab4c90'],
    ['https://my-mac.example.ts.net/', 'http://my-mac.example.ts.net/t/Ab4c90'],
    ['https://my-mac.example.ts.net/', 'my-mac.example.ts.net/t/Ab4c90'],
    ['http://my-mac.example.ts.net/', 'https://my-mac.example.ts.net/?token=Ab4c90'],
    ['https://my-mac.example.ts.net:7443/', 'my-mac.example.ts.net:443/t/Ab4c90'],
  ]) {
    const page = login(codeField, origin);
    page.install('서버');
    const result = page.paste(text);
    assert.equal(result.prevented, true, text);
    assert.equal(result.value, 'previous', text);
    assert.equal(result.edits, 0, text);
    assert.equal(result.message, differentAddress);
    assert.doesNotMatch(result.message, /Ab4c90|a9B|192\.0\.2|my-mac/, text);
    assert.equal(page.paste('Ab4c90').message, '', '맞는 코드를 넣으면 알림을 지운다');
  }
});

test('schemeless port 80 uses HTTPS and explicit default ports match', () => {
  const sample = 'a'.repeat(6);
  for (const [origin, address] of [
    ['https://viewer.example:80/', 'viewer.example:80'],
    ['https://viewer.example/', 'viewer.example:443'],
    ['http://viewer.example/', 'http://viewer.example:80'],
  ]) {
    const page = login(codeField, origin);
    page.install('서버');
    const result = page.paste(address + '/t/' + sample);
    assert.equal(result.value === sample && result.prevented && result.edits === 1 && result.message === '', true);
  }
});
