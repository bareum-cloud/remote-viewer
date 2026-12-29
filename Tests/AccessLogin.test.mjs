import { test } from 'node:test';
import assert from 'node:assert/strict';
import { fixture } from './AccessFixture.mjs';

const tick = () => new Promise(resolve => setImmediate(resolve));

function blocked(page, field, text) {
  const event = new Event('paste', {cancelable:true});
  Object.defineProperty(event, 'target', {value:field});
  let reachedHost = false;
  const host = () => { reachedHost = true; };
  page.window.addEventListener('paste', host);
  event.clipboardData = {getData: () => text};
  page.window.dispatchEvent(event);
  page.window.removeEventListener('paste', host);
  return event.defaultPrevented && !reachedHost;
}

for (const six of [false,true]) {
  test('manual submission without storage preserves each response: ' + (six ? 'six' : 'single'), async () => {
    const p = fixture({six});
    let submissions = 0;
    p.window.webkit.messageHandlers.bareumAuth.postMessage = async event => {
      assert.equal(event.kind, six ? 'six' : 'single');
      assert.ok(!event.id);
      submissions++;
      return '';
    };
    const cases = [[200,{ok:true}], [401,{error:'Incorrect passcode.'}],
      [401,{error:'Direct access has expired.'}], [429,{}], [400,{}]];
    for (const [status, body] of cases) {
      const work = p.submit('sample');
      await tick();
      assert.equal(p.requests.length, submissions);
      const request = p.requests.at(-1);
      assert.ok(JSON.parse(request.options.body).token === 'sample');
      request.done(status, body);
      const response = await work;
      assert.equal(response.status, status);
      assert.equal(await response.json(), body);
    }
    assert.equal(submissions, cases.length);
    p.window.webkit.messageHandlers.bareumAuth.postMessage = async () => false;
    await assert.rejects(p.submit('sample'));
    assert.equal(p.requests.length, cases.length);
  });

  test('waiting form blocks every paste before the host sees it: ' + (six ? 'six' : 'single'), () => {
    const p = fixture({six});
    let waiting = true;
    if (six) p.form.classList.contains = name => name === 'pending' && waiting;
    else p.ids.authSubmit.matches = selector => selector === ':disabled' && waiting;
    assert.equal(p.login.inspect().ready,false);
    for (const field of p.fields) {
      for (const text of ['https://other.example/t/sample', 'https://example.org/t/sample', 'x']) {
        assert.ok(blocked(p,field,text));
      }
    }
    assert.ok(p.fields.every(f => !f.value));
    assert.equal(p.requests.length,0);
    waiting = false;
    assert.equal(blocked(p,p.fields[0],'x'),false);
  });
}

test('paste stays blocked until all manual requests settle even without host indicators', async () => {
  const p = fixture({six:true});
  const first = p.submit('first'), last = p.submit('last');
  const paste = () => blocked(p,p.fields[5],'x');
  assert.ok(paste());
  await tick();
  p.requests[1].done(200);
  await last;
  assert.ok(paste());
  p.requests[0].reject(new TypeError());
  await assert.rejects(first);
  assert.equal(paste(),false);
});

test('unobserved auth cannot follow an external base or destination', async () => {
  const {window,document,requests,submit} = fixture();
  const post = {method:'post'};
  const url = 'https://other.example/api/auth';
  await assert.rejects(window.fetch(url, post));
  await assert.rejects(window.fetch(new Request(url),post));
  document.baseURI = 'https://other.example/';
  assert.equal(submit('sample'), undefined);
  await assert.rejects(window.fetch('/api/auth', post));
  await assert.rejects(window.fetch(new Request('https://example.org/api/auth',{method:'POST'})));
  document.baseURI = 'invalid';
  await assert.rejects(window.fetch('/api/auth', post));
  assert.equal(requests.length,0);
});

test('origin is checked again after the request number arrives', async () => {
  const p = fixture();
  const work = p.submit('sample');
  p.document.baseURI = 'https://other.example/';
  await assert.rejects(work);
  assert.equal(p.requests.length,0);
  assert.equal(p.posted.at(-1).outcome,'unsent');
});

test('password field is never read or remembered', async () => {
  const p = fixture({password:true});
  Object.defineProperty(p.fields[0],'value',{get(){assert.fail()},set(){assert.fail()}});
  assert.equal(p.login.inspect().ready,false);
  const work = p.submit('sample');
  p.requests[0].done(200);
  await work;
  assert.equal(p.posted.length,0);
});

test('automatic request needs its own reservation, leaves every field empty and never posts to page', async () => {
  for (const six of [false,true]) {
    const p = fixture({six});
    const {doc,serial,kind} = p.login.inspect();
    assert.equal(p.login.reserve(doc,serial,'t'),true);
    assert.equal(await p.send('wrong',kind,'sample'),'unsent');
    assert.equal(p.submit('sample'),undefined);
    const work = p.send('t',kind,'sample');
    assert.equal(p.requests.length,1);
    const [{url,options}] = p.requests;
    assert.equal(url,'https://example.org/api/auth');
    assert.deepEqual([options.mode,options.redirect,options.credentials,options.cache],
                     ['same-origin','error','same-origin','no-store']);
    assert.ok(p.fields.every(f=>!f.value));
    p.requests[0].done(200,{ok:true});
    assert.equal(await work,'accepted');
    assert.equal(p.posted.length,0);
  }
});

test('manual attempts use the body, preserve the response and drain out of order before leave', async () => {
  const p = fixture({six:true});
  const cases = [
    [200,{ok:true,codeVerified:true},'verified'],[200,{ok:true,codeVerified:false},'bypassed'],
    [200,{},'accepted'],[200,{ok:true},'accepted'],[200,{ok:false},'unknown'],[200,[],'unknown'],
    [401,{error:'Incorrect passcode.'},'denied'],[401,{error:'Invalid access token.'},'denied'],
    [401,{error:'Authentication required.'},'ambiguous'],[401,{error:'Direct access has expired.'},'expired'],
    [401,{},'unknown'],[429,null,'limited:60'],[503,null,'retry'],[200,{},'unknown',true]
  ];
  const works = cases.map((_,i)=>p.submit('sample'+i));
  await tick();
  let done = false;
  const leave = p.window.bareumLeave().then(()=>done=true);
  await assert.rejects(p.window.fetch('/api/auth',{method:'POST'}));
  for (let i=cases.length-1;i>=0;--i) {
    assert.equal(done,false);
    const [status,body,outcome,redirected] = cases[i];
    p.requests[i].done(status,body,redirected);
    assert.equal(await (await works[i]).json(),body);
    assert.ok(p.posted[i].token === 'sample'+i);
    assert.equal(p.posted.at(-1).id,String(i+1));
    assert.equal(p.posted.at(-1).outcome,outcome);
  }
  await leave;
  assert.equal(done,true);
});

test('a Request method and an explicit override both use the protected transport', async () => {
  const p = fixture();
  const url = 'https://example.org/api/auth';
  const request = new Request(url, {method:'POST'});
  const works = [p.window.fetch(request), p.window.fetch(new Request(url), {method:'post'})];
  assert.equal(p.requests.length,2);
  for (const r of p.requests) {
    assert.equal(r.options.redirect,'error');
    assert.equal(r.options.credentials,'same-origin');
    r.done(200);
  }
  await Promise.all(works);
  assert.equal(p.posted.length,0);
});

test('a lost response and an unrelated denial cannot reject the saved value', async () => {
  const p = fixture();
  const work = p.submit('sample');
  await tick();
  p.requests[0].reject(new TypeError());
  await assert.rejects(work);
  assert.equal(p.posted.at(-1).outcome,'unknown');
  const other = p.window.fetch('/api/status');
  p.requests[1].done(401,{error:'Incorrect passcode.'});
  await other;
  assert.equal(p.posted.length,2);
});

test('replacement of a field cancels the reservation before isolated submission', async () => {
  const p = fixture({six:true});
  const {doc,serial,kind} = p.login.inspect();
  assert.ok(p.login.reserve(doc,serial,'ticket'));
  p.ids.authDigit2 = p.fields[1] = {...p.fields[1]};
  p.login.inspect();
  assert.equal(p.form.inert,false);
  assert.equal(await p.send('ticket',kind,'sample'),'unsent');
  assert.equal(p.requests.length,0);
});

test('automatic limits use Retry-After and preserve verification', async () => {
  for (const [status,body,expected] of [[429,{},'limited:95'],[200,{ok:true,codeVerified:true},'verified']]) {
    const p = fixture();
    const {doc,serial,kind} = p.login.inspect();
    p.login.reserve(doc,serial,'t');
    const result = p.send('t',kind,'sample');
    p.requests[0].done(status,body,false,'95');
    assert.equal(await result,expected);
  }
});

test('the countdown leaves input enabled and clears on typing or reservation', () => {
  for (const typing of [true,false]) {
    const p = fixture();
    const notice = {textContent:''};
    p.ids['bareum-login-help'] = {lastElementChild:notice};
    const {doc,serial} = p.login.inspect();
    p.login.countdown(doc,'waiting');
    assert.equal(notice.textContent,'waiting');
    assert.ok(!p.form.inert);
    if (typing) {
      const event = new Event('beforeinput');
      Object.defineProperty(event,'target',{value:p.fields[0]});
      p.window.dispatchEvent(event);
      p.login.countdown(doc,'late');
    }
    assert.equal(p.login.reserve(doc,serial,'t'),!typing);
    assert.equal(notice.textContent,'');
    assert.equal(p.requests.length,0);
  }
});
