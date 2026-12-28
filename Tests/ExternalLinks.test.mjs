import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { test } from 'node:test';
import { runInNewContext } from 'node:vm';

const source = file => readFileSync(new URL(`../Sources/CokacRemoteViewer/${file}.swift`, import.meta.url), 'utf8');
const inputScript = source('BareumOpenRequest').match(/static let script = """\n([\s\S]+?)\n    """/)[1];
const linkScript = source('PageBridge').match(/static let externalLinkScript = """\n([\s\S]+?)\n    """/)[1];

test('a trusted click can open the sign-in link while remote input is waiting', () => {
  const listeners = new Map();
  const opened = [];
  const login = { hidden: false };
  const stage = {};
  const window = {
    addEventListener(name, listener) {
      if (!listeners.has(name)) listeners.set(name, []);
      listeners.get(name).push(listener);
    },
    webkit: { messageHandlers: { bareumExternalLink: { postMessage: body => opened.push(body.url) } } },
  };
  class Anchor {
    constructor(href, download) {
      this.href = href;
      this.download = download;
    }
    hasAttribute(name) {
      return name === 'href' || (name === 'download' && this.download);
    }
  }
  const context = {
    window, URL, HTMLAnchorElement: Anchor,
    document: { getElementById: id => id === 'connection' ? login : null },
    location: new URL('https://host.example.org:7453/'),
  };
  runInNewContext(inputScript, context);
  runInNewContext(linkScript, context);
  window.bareumSetInput('waiting');

  function click(isTrusted, link, container = login) {
    let stopped = false;
    const event = {
      isTrusted, defaultPrevented: false,
      composedPath: () => [{}, link, container],
      preventDefault() { this.defaultPrevented = true; },
      stopImmediatePropagation() { stopped = true; },
    };
    for (const listener of listeners.get('click')) {
      listener(event);
      if (stopped) break;
    }
    return event.defaultPrevented;
  }
  const sourceLink = new Anchor('https://example.org/source');
  assert.equal(click(false, sourceLink), false);
  assert.equal(click(true, new Anchor('file:///tmp/example')), false);
  assert.equal(click(true, new Anchor('https://host.example.org:7453/')), false);
  assert.equal(click(true, new Anchor('https://example.org/archive', true)), false);
  assert.deepEqual(opened, []);
  assert.equal(click(true, sourceLink), true);
  assert.deepEqual(opened, [sourceLink.href]);
  assert.equal(click(true, sourceLink, stage), true);
  assert.deepEqual(opened, [sourceLink.href]);
  window.bareumSetInput('enabled');
  assert.equal(click(false, sourceLink, stage), false);
  assert.deepEqual(opened, [sourceLink.href]);
});
