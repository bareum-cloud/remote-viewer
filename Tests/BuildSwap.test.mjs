import { test } from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync, spawnSync } from 'node:child_process';
import { existsSync, mkdirSync, mkdtempSync, readFileSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';

test('first publication, replacement, and failed archival keep a complete output app', () => {
  const dir = mkdtempSync(join(tmpdir(), 'viewer-swap-'));
  const helper = join(dir, 'swap-app');
  execFileSync('xcrun', ['clang', '-Wall', '-Wextra', '-Werror',
    fileURLToPath(new URL('../scripts/swap-app.c', import.meta.url)), '-o', helper]);

  const staged = join(dir, 'staged app');
  const output = join(dir, 'output app');
  const previous = join(dir, 'previous app');
  const stage = version => {
    mkdirSync(staged);
    writeFileSync(join(staged, 'version'), version);
  };
  const read = app => readFileSync(join(app, 'version'), 'utf8');
  const publish = () => spawnSync(helper, [staged, output, previous]).status;
  stage('first');
  assert.equal(publish(), 0);
  assert.equal(read(output), 'first');
  assert.equal(existsSync(previous), false);

  stage('second');
  assert.equal(publish(), 0);
  assert.equal(read(output), 'second');
  assert.equal(read(previous), 'first');

  // 보관 경로가 이미 차 있으면 원자 교체 뒤 앞 앱을 준비 폴더에 둔다.
  stage('third');
  assert.equal(publish(), 1);
  assert.equal(read(output), 'third');
  assert.equal(read(staged), 'second');
  assert.equal(read(previous), 'first');
});
