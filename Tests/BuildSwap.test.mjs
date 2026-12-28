import { test } from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync, spawnSync } from 'node:child_process';
import { existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, writeFileSync } from 'node:fs';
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

test('installation verifies the staged copy before migrating the old app name', () => {
  const dir = mkdtempSync(join(tmpdir(), 'viewer-install-'));
  const bin = join(dir, 'bin');
  mkdirSync(bin);
  writeFileSync(join(bin, 'codesign'), '#!/bin/bash\n[[ ${VERIFY_FAIL:-0} == 0 ]]\n', { mode: 0o755 });
  function fixture(path, version) {
    mkdirSync(join(path, 'Contents'), { recursive: true });
    writeFileSync(join(path, 'Contents', 'Info.plist'),
      `<?xml version="1.0"?><plist version="1.0"><dict>
        <key>CFBundleIdentifier</key><string>cloud.bareum.remote</string>
        <key>CFBundleShortVersionString</key><string>${version}</string>
      </dict></plist>`);
    return path;
  }
  const apps = join(dir, 'apps');
  const newName = 'Bareum Remote Viewer.app';
  const oldName = 'Bareum Remote.app';
  const oldApp = fixture(join(apps, oldName), '1.1.0');
  const newApp = fixture(join(dir, newName), '1.2.3');
  const output = join(apps, newName);
  const script = fileURLToPath(new URL('../scripts/install-viewer.sh', import.meta.url));
  const install = (source, fail = 0) => spawnSync('bash', [script, source, apps], {
    encoding: 'utf8',
    env: { ...process.env, PATH: `${bin}:${process.env.PATH}`, VERIFY_FAIL: String(fail) },
  });
  assert.notEqual(install(newApp, 1).status, 0);
  assert.ok(existsSync(oldApp));
  assert.ok(!existsSync(output));
  const updated = install(newApp);
  assert.equal(updated.status, 0, updated.stderr);
  assert.ok(existsSync(output));
  assert.ok(!existsSync(oldApp));
  const backup = readdirSync(apps).map(folder => join(apps, folder, 'previous', oldName)).find(existsSync);
  assert.ok(backup);
  const reverted = install(backup);
  assert.equal(reverted.status, 0, reverted.stderr);
  assert.ok(existsSync(oldApp));
  assert.ok(!existsSync(output));
});
