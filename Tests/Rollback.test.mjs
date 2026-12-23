import { test } from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdtempSync, writeFileSync, readFileSync, readdirSync, statSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

test('1.1 export keeps latest list and a private 1.2 copy', () => {
  const dir = mkdtempSync(join(tmpdir(), 'viewer-list-'));
  const file = join(dir, 'servers.json');
  const original = JSON.stringify({formatVersion:1, servers:[{name:'auto', languageKey:'auto'},
    {name:'new', languageKey:'lang1'}], recent:['https://example.org/']});
  writeFileSync(file, original);
  execFileSync('swift', ['scripts/rollback-list.swift', file]);
  const backup = join(dir, readdirSync(dir).find(name => name !== 'servers.json'));
  assert.equal(readFileSync(backup, 'utf8'), original);
  for (const path of [file, backup]) assert.equal(statSync(path).mode & 0o777, 0o600);
  assert.deepEqual(JSON.parse(readFileSync(file)), {servers:[{name:'auto', languageKey:'control-option-space'},
    {name:'new', languageKey:'lang1'}], recent:['https://example.org/']});
});
