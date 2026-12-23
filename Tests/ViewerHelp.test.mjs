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
