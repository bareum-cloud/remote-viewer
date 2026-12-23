import { test } from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, mkdirSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { execFileSync, spawnSync } from 'node:child_process';

const script = fileURLToPath(new URL('../scripts/upstream-check.sh', import.meta.url));

function fixture(t, conflict = false) {
  const temp = mkdtempSync(join(tmpdir(), 'bareum-upstream-test-'));
  t.after(() => execFileSync('/usr/bin/find', [temp, '-depth', '-delete']));
  const repo = join(temp, 'repo');
  const bin = join(temp, 'bin');
  mkdirSync(repo);
  mkdirSync(bin);
  for (const tool of ['swift', 'node']) {
    writeFileSync(join(bin, tool), `#!/bin/sh\nprintf '%s\\n' '${tool} 시험'\n`, {mode: 0o755});
  }
  const git = (...args) => execFileSync('git', args, {cwd: repo, encoding: 'utf8'}).trim();
  git('init', '-q', '-b', 'main');
  git('config', 'user.name', 'Viewer Test');
  git('config', 'user.email', 'viewer@example.invalid');
  git('config', 'commit.gpgSign', 'false');
  const put = (file, value) => writeFileSync(join(repo, file), value + '\n');
  put('common.txt', 'base');
  git('add', 'common.txt');
  git('commit', '-qm', 'base');
  git('switch', '-qc', 'incoming');
  const changed = conflict ? 'common.txt' : 'incoming.txt';
  put(changed, 'incoming');
  git('add', changed);
  git('commit', '-qm', 'upstream');
  git('switch', '-q', 'main');
  put('common.txt', 'local');
  git('add', 'common.txt');
  git('commit', '-qm', 'local');
  put('common.txt', 'uncommitted');
  const before = git('status', '--porcelain=v1', '--branch');
  const refs = git('show-ref');

  const result = spawnSync('/bin/bash', [script, repo, 'refs/heads/incoming'], {
    cwd: repo, encoding: 'utf8', env: {...process.env, PATH: `${bin}:${process.env.PATH}`},
    timeout: 20000,
  });
  assert.ifError(result.error);
  assert.equal(git('status', '--porcelain=v1', '--branch'), before);
  assert.equal(git('show-ref'), refs);
  return {...result, output: result.stdout + result.stderr};
}

test('upstream check tests a clean merge without changing the original worktree or refs', t => {
  const result = fixture(t);
  assert.equal(result.status, 0, result.output);
  assert.match(result.output, /swift 시험/);
  assert.match(result.output, /node 시험/);
});

test('upstream check reports a conflicting file and leaves the original untouched', t => {
  const result = fixture(t, true);
  assert.equal(result.status, 1, result.output);
  assert.match(result.output, /^common\.txt$/m);
  assert.doesNotMatch(result.output, /swift 시험|node 시험/);
});
