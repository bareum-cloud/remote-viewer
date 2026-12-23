// Run with node --test Tests/StreamMonitor.test.mjs, no dependencies.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';

const swift = readFileSync(new URL('../Sources/CokacRemoteViewer/StreamMonitor.swift', import.meta.url), 'utf8');
const strings = readFileSync(new URL('../Sources/CokacRemoteViewer/Strings.swift', import.meta.url), 'utf8');
const streamHelp = strings.match(/static let streamHelp = text\((".*?"), /)[1];
const script = swift.split('#"""')[1].split('"""#')[0]
  .replace(String.raw`\#(Strings.javascriptLiteral(Strings.streamHelp))`, streamHelp);

function setup(rvfc = true, {state = 'connected', fetch = async (_, options) => options} = {}) {
  let now = 0, tick, callback, frame = 0, src, attachments = 0;
  const logs = [], sent = [], overlay = {hidden:true};
  const hints = [];
  const card = {append: hint => hints.push(hint)};
  overlay.querySelector = selector => selector === '.connectionCard' ? card : null;
  const track = Object.assign(new EventTarget(), {readyState:'live', kind:'video', id:'a'});
  const stream = src = {getVideoTracks:()=>[track], getAudioTracks:()=>[]};
  const stage = {contains: node => node === video};
  const video = Object.assign(new EventTarget(), {
    readyState:4, paused:false, currentTime:0, videoWidth:1920, videoHeight:1080,
    async play() { this.paused = false; },
  });
  Object.defineProperty(video, 'srcObject', {
    get:()=>src, set:value=>{ src=value; attachments++; }
  });
  if (rvfc) video.requestVideoFrameCallback = fn => { callback=fn; return 1; };
  const stats = {id:'v', kind:'video', type:'inbound-rtp', framesDecoded:10, framesReceived:10, bytesReceived:1000};
  const channel = Object.assign(new EventTarget(), {label:'input', readyState:'open', bufferedAmount:0, send:msg=>sent.push(msg)});
  class Peer extends EventTarget {
    connectionState='new';
    signalingState='stable';
    iceConnectionState='checking';
    iceGatheringState='complete';
    createDataChannel(label) { return label === 'input' ? channel : {label}; }
    async setRemoteDescription(description) {
      if (description.type !== 'answer') throw new Error('invalid answer');
      await description.pending;
    }
    close() { this.connectionState = 'closed'; }
    getReceivers() { return [{track}]; }
    async getStats() { return new Map([['v',{...stats,timestamp:now}]]); }
  }
  const listeners = {};
  const window = {fetch, RTCPeerConnection:Peer, webkit:{messageHandlers:{trvStats:{postMessage:m=>logs.push(m.line)}}},
    addEventListener:(name,fn)=>listeners[name]=fn, dispatchEvent:event=>listeners[event.type]?.(event)};
  const document = Object.assign(new EventTarget(), {
    hidden:false, hasFocus:()=>true, getElementById:id=>({stage,screen:video,connection:overlay})[id],
    createElement: () => ({style: {}, hidden: false})
  });
  vm.runInNewContext(script, {window, document, AbortController, Event, performance:{now:()=>now}, setInterval:(fn,ms)=>{ if(ms===1000) tick=fn; }});
  const pc = new Peer();
  pc.connectionState = state;
  assert.equal(pc.createDataChannel('input'), channel);
  pc.createDataChannel('mouse');
  async function step({bytes=6000,received=30,decoded=30,shown=30,clock=1,elapsed=1000}={}) {
    now+=elapsed;
    stats.bytesReceived+=bytes;
    stats.framesReceived+=received;
    stats.framesDecoded+=decoded;
    video.currentTime+=clock;
    if(shown) callback?.(now,{presentedFrames:frame+=shown});
    tick();
    await new Promise(setImmediate);
    assert.ok(!logs.some(l=>l.includes('monitor error')),logs.at(-1));
  }
  async function run(n,opts) { while(n-- > 0) await step(opts); }
  return {run, step, logs, sent, window, channel, video, pc, overlay, document, stream, track, hints,
          attachments:()=>attachments, fire:name=>listeners[name]({target:video})};
}
const idle = {bytes:0,received:0,decoded:0,shown:0,clock:0};

const answer = {type: 'answer', sdp: 'sample payload 192.0.2.1'};
const visible = m => m.hints.filter(hint => !hint.hidden).length;

test('only an applied answer on a peer still in new after five seconds shows help', async t => {
  for (const [label, prepare, expected] of [
    ['initial stalled peer', m => m.pc.setRemoteDescription(answer), 1],
    ['waiting for host installation', async () => {}, 0],
    ['initial retry after installation', async m => {
      await m.pc.setRemoteDescription(answer);
      m.pc.connectionState = 'connecting';
    }, 0],
    ['automatic reconnection', async m => {
      await m.pc.setRemoteDescription(answer);
      m.pc.connectionState = 'connecting';
      m.pc.iceConnectionState = 'checking';
    }, 0],
    ['first frame retry', async m => {
      await m.pc.setRemoteDescription(answer);
      m.pc.connectionState = 'connected';
      m.video.srcObject = null;
    }, 0],
    ['screen switch', async m => {
      await m.pc.setRemoteDescription(answer);
      new m.pc.constructor().createDataChannel('input');
    }, 0],
    ['rejected answer', m => assert.rejects(m.pc.setRemoteDescription({type: 'wrong'}), /invalid answer/), 0],
    ['close before deadline', async m => {
      await m.pc.setRemoteDescription(answer);
      m.pc.close();
    }, 0],
    ['late answer for replaced peer', async m => {
      const applying = m.pc.setRemoteDescription(answer);
      new m.pc.constructor().createDataChannel('input');
      await applying;
    }, 0],
  ]) {
    await t.test(label, async () => {
      const m = setup(true, {state: 'new'});
      await prepare(m);
      await m.step({elapsed: 4900});
      assert.equal(visible(m), 0);
      if (expected) await m.pc.setRemoteDescription(answer);
      await m.step({elapsed: 100});
      assert.equal(visible(m), expected);
      await m.step();
      assert.equal(m.hints.length, expected);
      assert.equal(m.logs.filter(line => line.includes('connection wait 5s')).length, expected);
      if (expected) {
        assert.match(m.hints[0].textContent, /로컬 네트워크 허용 창.*새로고침/);
        assert.ok(m.logs.includes('pc1 setRemoteDescription completed'));
        assert.ok(m.logs.some(line => line.endsWith('connection wait 5s signaling=stable ice=checking gathering=complete')));
        assert.doesNotMatch([...m.logs, m.hints[0].textContent].join('\n'), /sample payload|192\.0\.2\.1/);
      }
    });
  }
});

test('a peer connecting at 4.9 seconds never shows help', async () => {
  const m = setup(true, {state: 'new'});
  await m.pc.setRemoteDescription(answer);
  await m.step({elapsed: 4900});
  m.pc.connectionState = 'connecting';
  await m.step({elapsed: 100});
  assert.equal(m.hints.length, 0);
});

test('help disappears on the next tick after progress, close, or replacement', async () => {
  for (const stop of [m => { m.pc.connectionState = 'connecting'; }, m => m.pc.close(),
    m => new m.pc.constructor().createDataChannel('input')]) {
    const m = setup(true, {state: 'new'});
    await m.pc.setRemoteDescription(answer);
    await m.run(5);
    assert.equal(visible(m), 1);
    stop(m);
    await m.step();
    assert.equal(visible(m), 0);
  }
});

test('offer errors, HTTP errors, and a pending or failed body leave retry to the host', async () => {
  let response;
  const m = setup(true, {state: 'new', fetch: () => response});
  const sendOffer = () => m.window.fetch('/api/offer', post(offer));
  response = Promise.reject(new TypeError('request to 192.0.2.1 failed'));
  assert.equal(sendOffer(), response);
  await assert.rejects(response, /failed/);
  assert.equal(m.logs.at(-1), 'offer end kind=initial error=TypeError');
  response = Promise.resolve(new Response(null, {status: 403}));
  assert.equal((await sendOffer()).ok, false);
  assert.equal(m.logs.at(-1), 'offer end kind=initial status=403');
  response = Promise.resolve({ok: true, json: async () => { throw new Error('body failed'); }});
  await assert.rejects((await sendOffer()).json(), /body failed/);

  let finishBody;
  const body = new Promise(resolve => { finishBody = resolve; });
  const successful = {ok: true, status: 200, json: () => body};
  response = Promise.resolve(successful);
  assert.equal(sendOffer(), response);
  assert.equal(await response, successful);
  assert.equal(m.logs.at(-1), 'offer end kind=initial status=200');
  assert.doesNotMatch(m.logs.join('\n'), /192\.0\.2\.1|m=video/);
  const applying = successful.json().then(description => m.pc.setRemoteDescription(description));
  await m.run(6);
  assert.equal(m.hints.length, 0);
  finishBody(answer);
  await applying;
  await m.run(4);
  assert.equal(m.hints.length, 0);
  await m.step();
  assert.equal(visible(m), 1);
});

test('static screen remains idle, one input without media prompts a single keyframe', async()=>{
  const m=setup();
  await m.run(3); await m.run(20,idle);
  assert.deepEqual(m.sent,[]);
  m.fire('keydown'); await m.run(12,idle);
  assert.deepEqual(m.sent,['request-keyframe']);
  assert.equal(m.attachments(),0);
});
for (const [label,received] of [['DECODE-GAP',20],['FRAME-GAP',0]]) {
  test(label+' requests a rate-limited keyframe without touching the element',async()=>{
    const m=setup();
    await m.run(3);
    await m.run(6,{received,decoded:0,shown:0});
    assert.deepEqual(m.sent,['request-keyframe']);
    assert.equal(m.attachments(),0);
    await m.step();
    assert.ok(m.logs.some(l=>l.includes('RESUMED after='+label)));
  });
}
test('display stall keeps stream, channel and tracks, one bad sample does not trigger',async()=>{
  const m=setup();
  await m.run(3);
  await m.step({shown:0}); await m.step();
  assert.equal(m.attachments(),0);
  await m.run(45,{shown:0});
  assert.deepEqual(m.sent,[]);
  assert.equal(m.attachments(),0);
  assert.equal(m.video.srcObject,m.stream);
  assert.equal(m.channel.readyState,'open');
  await m.step();
  assert.ok(m.logs.some(l=>l.includes('RESUMED after=PRESENT-GAP')));
});
test('absent callbacks are unknown and clock recovery needs a previously working clock',async()=>{
  const m=setup(false);
  await m.run(5,{clock:0}); await m.run(5);
  assert.equal(m.attachments(),0);
  assert.ok(m.logs.some(l=>l.includes('shown=-')));
  await m.run(3,{clock:0});
  assert.equal(m.attachments(),0);
  assert.ok(m.logs.some(l=>l.includes('GAP CLOCK-GAP')));
});
test('pause after initial playback uses play without reattaching',async()=>{
  const m=setup(); m.video.paused=true;
  await m.run(4); assert.ok(m.video.paused);
  m.video.paused=false; await m.run(3);
  m.video.paused=true; await m.run(3,{shown:0});
  assert.equal(m.video.paused,false);
  assert.equal(m.attachments(),0);
});
test('hidden, overlay, unavailable input, ended and closed sessions',async()=>{
  const m=setup(); await m.run(3);
  m.document.hidden=true; await m.run(4,{shown:0});
  m.document.hidden=false; m.overlay.hidden=false; await m.run(4,{shown:0});
  m.overlay.hidden=true; m.channel.bufferedAmount=100000;
  await m.run(5,{decoded:0,shown:0});
  m.channel.bufferedAmount=0; m.channel.readyState='closed';
  await m.run(4,{decoded:0,shown:0});
  m.track.readyState='ended'; await m.run(4,{shown:0});
  m.pc.connectionState='closed'; await m.step();
  assert.equal(m.attachments(),0);
  assert.deepEqual(m.sent,[]);
});
test('time without a connection is not reported as a timer delay',async()=>{
  const m=setup();
  await m.run(3);
  m.pc.connectionState='closed';
  await m.run(15);
  assert.ok(m.logs.some(l=>l.endsWith(' closed')));
  const next=new m.pc.constructor();
  next.connectionState='connected';
  next.createDataChannel('input');
  await m.run(3);
  assert.ok(m.logs.some(l=>l.startsWith('pc2 connected')));
  assert.ok(!m.logs.some(l=>l.includes('timer gapMs')),m.logs.find(l=>l.includes('timer gapMs')));
});

test('a late stats result cannot restore a retired session',async()=>{
  const m=setup(); await m.run(3); await m.step({shown:0});
  let resolve;
  const report=await m.pc.getStats();
  m.pc.getStats=()=>new Promise(r=>resolve=r);
  await m.step({shown:0});
  m.video.srcObject=null;
  resolve(report); await new Promise(setImmediate);
  assert.equal(m.video.srcObject,null);
  assert.equal(m.attachments(),1); // Only the retirement above.
  assert.deepEqual(m.sent,[]);
});
test('manual marker refreshes the active stream only',async()=>{
  const m=setup(); await m.run(3);
  m.fire('trv-refresh-video');
  assert.deepEqual(m.sent,['request-keyframe']);
  assert.equal(m.attachments(),0);
  m.overlay.hidden=false;
  m.fire('trv-refresh-video');
  assert.deepEqual(m.sent,['request-keyframe']);
  assert.equal(m.attachments(),0);
});

test('recorded H265 stall: 489 presented, decoding continues, no empty video or retry loop',async()=>{
  const m=setup();
  await m.step(idle); // Attach frame callback before the recorded sequence.
  await m.step({decoded:471,received:472,shown:478});
  await m.step({decoded:61,received:60,shown:11});
  await m.step({decoded:60,received:61,shown:0});
  await m.step({decoded:61,received:60,shown:0});
  assert.ok(m.logs.some(l=>l.includes('decoded=663') && l.includes('presented=489')));
  await m.run(18,{decoded:11,received:11,shown:0});
  assert.deepEqual(m.sent,[]);
  assert.equal(m.attachments(),0);
  assert.equal(m.video.srcObject,m.stream);
  assert.equal(m.video.paused,false);
  await m.step({shown:9});
  assert.ok(m.logs.some(l=>l.includes('RESUMED after=PRESENT-GAP')));
  await m.run(3,{shown:0});
  assert.equal(m.sent.length,0);
  assert.equal(m.attachments(),0);
});

const uri = 'http://www.webrtc.org/experiments/rtp-hdrext/playout-delay';
const post = body => ({method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(body)});
const offer = {
  preferredCodec:'H265', hevcLevel:123, audio:true, displayID:'private-display',
  sdp:['v=0','m=video 9 UDP/TLS/RTP/SAVPF 104 96','a=mid:0',
       'a=extmap:3 http://www.ietf.org/id/draft-holmer-rmcat-transport-wide-cc-extensions-01',
       'a=extmap:5 '+uri,'a=rtpmap:104 H265/90000','a=rtpmap:96 H264/90000',
       'm=audio 9 UDP/TLS/RTP/SAVPF 111','a=mid:1','a=rtpmap:111 opus/48000/2',''].join('\r\n')
};

test('initial offer keeps codecs, TWCC, audio and the local description intact',async()=>{
  const {window,logs}=setup();
  const original=post(offer);
  const result=await window.fetch('/api/offer',original);
  const sdp=offer.sdp.replace('a=extmap:5 '+uri+'\r\n','');
  assert.deepEqual(JSON.parse(result.body),{...offer,sdp});
  assert.equal(result.headers,original.headers);
  assert.deepEqual(JSON.parse(original.body),offer);
  assert.ok(logs.some(l=>l.includes('playoutDelay=removed')));
  assert.ok(!logs.join('').includes('private-display'));
  assert.equal(await window.fetch('/api/offer',result),result);
  assert.equal(await window.fetch('/api/status',original),original);
  assert.equal(await window.fetch('https://other.example/api/offer',original),original);
});

test('audio renegotiation only removes the exact video extension, including directional IDs',async()=>{
  const {window}=setup();
  const before='v=0\nm=audio 9 UDP/TLS/RTP/SAVPF 111\na=extmap:5 '+uri+'\nm=video 9 UDP/TLS/RTP/SAVPF 104\n';
  const after='a=extmap:4 '+uri+'-other\na=rtpmap:104 H265/90000\n';
  const options=post({sdp:before+'a=extmap:12/recvonly '+uri+'\n'+after});
  const result=await window.fetch('/api/sessions/s1/audio',options);
  assert.deepEqual(JSON.parse(result.body),{sdp:before+after});
  assert.equal(await window.fetch('/api/sessions/s1/display',options),options);
});

test('answer and receiver targets are logged on change, without SDP data',async()=>{
  const m=setup();
  const receiver={track:m.track,jitterBufferTarget:30};
  m.pc.getReceivers=()=>[receiver];
  m.pc.remoteDescription={sdp:'m=video 9 UDP/TLS/RTP/SAVPF 104\r\n'};
  await m.run(3);
  receiver.jitterBufferTarget=null;
  await m.step();
  assert.equal(m.logs.filter(l=>l.includes('timing playoutDelay=off')).length,2);
  assert.ok(m.logs.some(l=>l.includes('timing playoutDelay=off jitterTargetMs=auto')));
  assert.ok(!m.logs.join('').includes('m=video'));
});

test('only the matching reliable channel flushes deferred releases before reporting recovery', () => {
  const m = setup();
  const input = m.window.trvInput;
  const original = input.generation();
  const events = [];
  m.window.addEventListener('trv-input-state', () => events.push(input.open(m.track) ? 'ready' : 'waiting'));
  m.pc.connectionState = 'disconnected';
  m.pc.dispatchEvent(new Event('connectionstatechange'));
  input.release(original, () => events.push('up'));
  assert.deepEqual(events, ['waiting']);
  m.pc.connectionState = 'connected';
  m.pc.dispatchEvent(new Event('connectionstatechange'));
  assert.deepEqual(events, ['waiting', 'up', 'ready']);

  m.channel.readyState = 'closed';
  m.channel.dispatchEvent(new Event('close'));
  assert.equal(input.open(m.track), false);
  const next = new m.pc.constructor();
  next.connectionState = 'connected';
  next.createDataChannel('input');
  input.release(original, () => events.push('stale up'));
  m.channel.readyState = 'open';
  m.channel.dispatchEvent(new Event('open'));
  assert.equal(input.open(m.track), true);
  assert.deepEqual(events, ['waiting', 'up', 'ready', 'waiting', 'waiting', 'ready']);
});
