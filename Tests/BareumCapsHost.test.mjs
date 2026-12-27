import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';

const source = readFileSync(new URL('../Sources/CokacRemoteViewer/BareumCapsHost.swift', import.meta.url), 'utf8');
const script = source.split('#"""')[1].split('"""#')[0];
const expected = 'https://example.org:7443/';
const endpoint = expected + 'api/status';

async function check(body, response = {}, page = expected) {
  const requests = [];
  const fetch = async (url, options) => {
    requests.push({url, ...options});
    return {url, status: 200, redirected: false, json: async () => body, ...response};
  };
  const result = await vm.runInNewContext('(async () => {' + script + '})()', {
    expected, location: new URL(page), URL, fetch, AbortSignal,
  });
  return {requests, result};
}

test('현재 연결의 로그인 상태로 같은 출처의 Mac 응답만 인정한다', async () => {
  const {requests, result} = await check({platform: 'macos'});
  assert.equal(result, true);
  assert.equal(requests.length, 1);
  const [request] = requests;
  assert.equal(request.url, endpoint);
  assert.equal(request.credentials, 'same-origin');
  assert.equal(request.mode, 'same-origin');
  assert.equal(request.cache, 'no-store');
  assert.equal(request.redirect, 'error');
  assert.equal((await check({platform: 'windows'})).result, false);
  for (const body of [null, {}, {platform: 'unknown'}, {platform: 'macos', ok: false},
      {platform: 'macos', error: 'login'}, {platform: 'macos', authRequired: true}]) {
    assert.equal((await check(body)).result, null);
  }
  for (const response of [{status: 401}, {status: 403}, {redirected: true}, {url: expected}]) {
    assert.equal((await check({platform: 'macos'}, response)).result, null);
  }
  assert.deepEqual(await check({platform: 'macos'}, {}, 'https://example.org/'), {requests: [], result: null});
});
