// Bareum — 실제로 주입하는 함수들을 읽어 두 환경을 따로 실행한다.
import {readFileSync} from 'node:fs';
import vm from 'node:vm';

export function script(file, name) {
  const source = readFileSync(new URL('../Sources/CokacRemoteViewer/' + file + '.swift', import.meta.url), 'utf8');
  const raw = source.split('let ' + name + ' = #"""')[1].split('"""#')[0];
  if (file !== 'LoginHelp' || name !== 'paste') return raw;
  const link = readFileSync(new URL('../Sources/CokacRemoteViewer/AccessLink.swift', import.meta.url), 'utf8');
  const pattern = link.match(/let codePattern = #"([^"]+)"#/)[1];
  return raw.replace(String.raw`\#(AccessLink.codePattern)`, () => pattern);
}

export function fixture({six = false, password = false, origin = 'https://example.org/'} = {}) {
  const location = new URL(origin);
  const window = new EventTarget();
  window.top = window;
  const posted = [], requests = [];
  window.webkit = {messageHandlers:{bareumAuth:{postMessage: async data => {
    posted.push(data);
    return data.id ? true : String(posted.length);
  }}}};
  window.fetch = (input, options) => new Promise((resolve,reject) => {
    const url = input instanceof Request ? input.url : input;
    requests.push({url,options,reject, done(status, body = {}, redirected = false, retryAfter = null) {
      const response = {url,redirected,status,headers:{get:()=>retryAfter},json:async () => body,clone:()=>({...response})};
      resolve(response);
    }});
  });
  const node = () => Object.assign(new EventTarget(), {
    closest: () => null, getClientRects: () => [1], matches: () => false, hasAttribute: () => false
  });
  const form = Object.assign(node(), {id:'authForm', tagName:'FORM', parentElement:node(), classList:{contains:()=>false},
    dataset:{}, onsubmit() {}});
  const fields = Array.from({length:six ? 6 : 1}, (_,i) => Object.assign(node(), {
    id:i ? 'authDigit' + (i+1) : 'authToken', form, type:six ? 'text' : 'password', value:'',
    autocomplete:six ? 'one-time-code' : 'current-password',
    getAttribute:() => password ? null : 'conn.authPlaceholder', oninput() {}, onpaste() {}, focus() {}
  }));
  const button = Object.assign(node(),{type:'submit',form});
  form.elements = six ? fields : [...fields,button];
  form.querySelectorAll = key => key === 'input' ? fields : six ? [{contains:()=>true}] : [];
  const ids = {authForm:form, connection:{contains:n=>n===form}, reconnect:{onclick() {}},
    ...Object.fromEntries(fields.map(f=>[f.id,f])), ...six ? {} : {authSubmit:button}};
  const document = {URL:location.href, baseURI:location.href,
    querySelector:key=>ids[key.slice(1)], querySelectorAll:key=>ids[key.slice(1)] ? [ids[key.slice(1)]] : []};
  const context = vm.createContext({window, document, location, URL, Event, Request, DOMException, crypto,
    remotePort:7443, lanPorts:[7444,7454],
    getComputedStyle:()=>({visibility:'visible'}), setTimeout, clearTimeout, AbortController, expected:origin});
  const common = script('AccessLogin','shared') + script('AccessCodeForm','shared');
  const isolated = vm.createContext({...context,window:{fetch:window.fetch}});
  isolated.window.top = isolated.window;
  vm.runInContext('(() => {' + common + script('SessionLogout','observe') +
    script('AccessCodeForm','page') + script('LoginHelp','paste') + script('AccessLogin','manual') + '})();',context);
  const send = vm.runInContext('(async (ticket,kind,code)=>{' + common + script('AccessLogin','automatic') + '})',isolated);
  function submit(token) {
    const event = new Event('submit',{cancelable:true});
    Object.defineProperties(event, {target:{value:form},eventPhase:{value:Event.AT_TARGET}});
    window.dispatchEvent(event);
    if (!event.defaultPrevented) return window.fetch('/api/auth',{method:'POST', body:JSON.stringify({token})});
  }
  return {window,document,fields,form,posted,requests,submit,send,login:window.bareumLogin,context,ids};
}
