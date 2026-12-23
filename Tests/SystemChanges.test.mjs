import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { readdirSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = fileURLToPath(new URL('../Sources/', import.meta.url));
const upstreamRemap = 'CokacRemoteViewer/CapsLockRemap.swift';

function sourceFiles(folder = '.') {
  return readdirSync(join(root, folder), { withFileTypes: true }).flatMap(entry => {
    const path = join(folder, entry.name);
    return entry.isDirectory() ? sourceFiles(path) : [path];
  });
}

const sources = new Map(sourceFiles().map(path => [path, readFileSync(join(root, path), 'utf8')]));

test('Sources에서 키 배열 변경을 호출하지 않는다', () => {
  const names = /\b(?:CapsLockRemap|CapsLockCapture|CapsLockHelper|CapsLockProcess|capsLockRemapState|hidutil|UserKeyMapping)\b|\.restoring\b/;
  const callers = [...sources].filter(([path, source]) => path !== upstreamRemap && names.test(source));
  assert.deepEqual(callers.map(([path]) => path), []);
});

test('키 배열 보조 프로세스 실행 인자가 없다', () => {
  const helpers = [...sources].filter(([, source]) => source.includes('--caps-lock-helper'));
  assert.deepEqual(helpers.map(([path]) => path), []);
});

test('외부 도구 실행과 시스템 설정 쓰기는 허용 목록으로 제한한다', () => {
  const launches = /\b(?:Process|NSTask|NSAppleScript|OSAScript)\s*[.(]|\b(?:posix_spawnp?|f?exec[lv][pPe]?e?|system|popen|OSAExecute|LSOpen\w*|openApplication)\s*\(/;
  const settings = /\b(?:CFPreferences\w*(?:Set|Synchronize)\w*|CGSSetSymbolicHotKeyEnabled|setEnabled)\s*(?=\(|")|\b(?:defaults|UserDefaults\.standard)\.(?:set\w*|remove\w*)\s*\(/;
  const actual = [...sources].filter(([path]) => path !== upstreamRemap).flatMap(([path, source]) =>
    source.split('\n').filter(line => launches.test(line) || settings.test(line)).map(line => [path, line.trim()]));

  // 프로세스가 끝난 뒤 남을 수 있는 시스템 설정은 시스템 단축키뿐이다.
  // 강제 종료 뒤 남은 단축키는 앱을 다시 열 때 복구한다. 복구 기록도 여기서 관리한다.
  const keyCapture = 'CokacRemoteViewer/KeyCapture.swift';
  assert.deepEqual(actual, [
    [keyCapture, 'fileprivate static let setEnabledFn = symbol("CGSSetSymbolicHotKeyEnabled", as: SetEnabledFn.self)'],
    [keyCapture, 'if setEnabled(id, false) == 0 { disabled.insert(Int(id)) } else { failed.append(id) }'],
    [keyCapture, 'defaults.set(Array(disabled), forKey: defaultsKey)'],
    [keyCapture, 'for id in disabled { _ = setEnabled(UInt32(id), true) }'],
    [keyCapture, 'defaults.removeObject(forKey: defaultsKey)'],
    [keyCapture, '_ = setEnabled(crashBuffer[index], true)'],
  ]);

  // 원본 파일은 호출되지 않는다. 내용이 바뀌면 이 예외를 다시 검토한다.
  const original = createHash('sha256').update(sources.get(upstreamRemap)).digest('hex');
  assert.equal(original, '5cb502a3089ff502be15562a4cabd0d7d5e819386d9af19015ec1fac0729e667', '2adb4be의 원본과 달라졌습니다');
});
