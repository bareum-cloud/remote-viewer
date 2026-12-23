import { test } from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { lstatSync, readFileSync, realpathSync } from 'node:fs';
import { isAbsolute, join, relative, sep } from 'node:path';
import { fileURLToPath } from 'node:url';

const list = process.env.BAREUM_FORBIDDEN_NAMES_FILE;
const root = realpathSync(fileURLToPath(new URL('../', import.meta.url)));

function namesFrom(text) {
  return text.split(/\r?\n/).map(line => line.trim().toLowerCase()).filter(Boolean);
}

function matches(value, names) {
  const folded = value.toLowerCase();
  return names.some(name => folded.includes(name));
}

test('forbidden-name matching covers file names and contents without regard to case', () => {
  const names = namesFrom(' private-fixture.invalid\r\n\n');
  assert.equal(matches('docs/PRIVATE-FIXTURE.INVALID.md', names), true);
  assert.equal(matches('A URL with private-fixture.invalid in its text', names), true);
  assert.equal(matches('public.example', names), false);
});

test('repository paths and text exclude internal infrastructure names', {
  skip: !list && 'BAREUM_FORBIDDEN_NAMES_FILE에 저장소 밖 금지 목록이 필요합니다.',
}, () => {
  let path;
  let names;
  try {
    path = realpathSync(list);
    const fromRoot = relative(root, path);
    if (fromRoot !== '..' && !fromRoot.startsWith(`..${sep}`) && !isAbsolute(fromRoot)) throw new Error();
    names = namesFrom(readFileSync(path, 'utf8'));
  } catch {
    assert.fail('저장소 밖 금지 목록을 읽지 못했습니다.');
  }
  assert.ok(names.length, '금지 목록이 비어 있습니다.');
  const paths = execFileSync('git', ['ls-files', '-z', '--cached', '--others', '--exclude-standard'],
    {cwd: root, encoding: 'utf8'}).split('\0').filter(Boolean);
  const utf8 = new TextDecoder('utf-8', {fatal: true});
  let count = 0;
  for (const file of new Set(paths)) {
    if (matches(file, names)) { count++; continue; }
    const candidate = join(root, file);
    let info;
    try { info = lstatSync(candidate); }
    catch (error) { if (error.code === 'ENOENT') continue; throw new Error('저장소 파일 상태를 읽지 못했습니다.'); }
    if (!info.isFile()) continue;
    let data;
    try { data = readFileSync(candidate); }
    catch { throw new Error('저장소 파일을 읽지 못했습니다.'); }
    if (data.includes(0)) continue;
    let source;
    try { source = utf8.decode(data); }
    catch { continue; }
    if (matches(source, names)) count++;
  }
  assert.equal(count, 0, '금지 목록의 이름이 경로 또는 내용에 있는 파일 수');
});
