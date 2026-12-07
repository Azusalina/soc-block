// Tests that Bilibili believes it runs inside its own iOS app, not a web browser.
//
// Bilibili's pages ask two questions (see description.md, "Bilibili app mode"):
//   1. Does the user agent say "BiliApp"?  (`/BiliApp|BiliComic/i`)
//   2. Is the app's JavaScript bridge there and does it answer?
//      (`window.biliInject`, or `webkit.messageHandlers.biliInject` on iOS)
// The native side builds the user agent from the catalog's `appIdentity.userAgent`
// (mirrored by `appUserAgent` below); SocBlock/Resources/bilibili-bridge.js
// provides the bridge. `BiliPage` is a small client written from the protocol the
// pages use, so these tests talk to the bridge the way Bilibili's pages do.
// Run with: node --test tests/*.test.mjs
import { test } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';

const bridgeScript = fs.readFileSync(new URL('../SocBlock/Resources/bilibili-bridge.js', import.meta.url), 'utf8');
const catalog = JSON.parse(
  fs.readFileSync(new URL('../SocBlock/Resources/catalog.json', import.meta.url), 'utf8')
);
const bilibili = catalog.find((service) => service.id === 'bilibili');

// What WebKit puts before `applicationNameForUserAgent` on an iPhone.
const webKitPrefix =
  'Mozilla/5.0 (iPhone; CPU iPhone OS 18_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) ';
// What every other service sends (BrowserModel.applicationName(for: nil)).
const safariUserAgent = webKitPrefix + 'Version/18.5 Mobile/15E148 Safari/604.1';

// Mirrors AppIdentity.applicationName(model:device:osVersion:locale:).
function appUserAgent({ model = 'iPhone', device = 'iphone', osVersion = '18.5', locale = 'zh-Hans_CN' } = {}) {
  const tokens = bilibili.appIdentity.userAgent
    .replaceAll('{model}', model)
    .replaceAll('{device}', device)
    .replaceAll('{osVersion}', osVersion)
    .replaceAll('{locale}', locale);
  return webKitPrefix + tokens;
}

// How Bilibili's pages decide they are inside the app.
const pageSeesApp = (userAgent) => /BiliApp|BiliComic/i.test(userAgent);

// A page on a Bilibili host with the bridge script injected, as WebKit does at
// document start. `fetch` stands in for the web API.
function makeBilibiliPage({
  href = 'https://m.bilibili.com/',
  userAgent = appUserAgent(),
  cookie = 'buvid3=0A1B2C3D-AAAA-BBBB-CCCC-0123456789ABinfoc; bili_jct=csrf-token-42; buvid_fp=fp-0099; SESSDATA=secret',
  fetch,
  hosts = bilibili.hosts
} = {}) {
  const timers = [];
  const url = new URL(href);
  const location = { href: url.href, hostname: url.hostname };
  const window = {
    navigator: { userAgent },
    location,
    setTimeout(callback) {
      timers.push(callback);
      return timers.length;
    },
    fetch,
    __socblockAppHosts: hosts
  };
  window.window = window;
  window.document = { cookie };
  const context = vm.createContext(window);
  vm.runInContext(bridgeScript, context);

  async function settle() {
    for (let round = 0; round < 10; round++) {
      while (timers.length > 0) timers.shift()();
      await new Promise((resolve) => setImmediate(resolve));
    }
  }

  return { window, context, settle, location };
}

// The calling side of Bilibili's js-bridge, written from its protocol.
class BiliPage {
  constructor(page) {
    this.page = page;
    const window = page.window;
    this.inApp = pageSeesApp(window.navigator.userAgent);
    const bridge = window.biliInject || (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.biliInject);
    this.bridge = bridge || null;
    this.callbacks = new Map();
    this.nextID = 1;
    if (bridge) {
      window.BiliJsBridge = { biliInject: bridge, callbacks: [], selfCallbackId: 1, inited: true, newVersion: true };
      bridge.biliCallbackReceived = (callbackId, result, alternative) => {
        const callback = this.callbacks.get(Number(callbackId));
        if (callback) callback(alternative || result);
      };
    }
  }

  // Posts `{ method, data: JSON }` like the iOS client and resolves with the answer.
  call(method, data = {}, { android = false } = {}) {
    const callbackId = this.nextID++;
    const answer = new Promise((resolve) => this.callbacks.set(callbackId, resolve));
    const payload = { ...data, callbackId };
    this.bridge.postMessage(
      android ? JSON.stringify({ method, data: payload }) : { method, data: JSON.stringify(payload) }
    );
    return answer;
  }

  // Calls and waits; `undefined` when the bridge does not answer.
  async ask(method, data, options) {
    let answer;
    let answered = false;
    this.call(method, data, options).then((value) => {
      answer = value;
      answered = true;
    });
    await this.page.settle();
    // Copy across the realm boundary, as WebKit's bridge would.
    return answered && answer !== undefined ? JSON.parse(JSON.stringify(answer)) : undefined;
  }
}

test('the catalog gives Bilibili an app identity, and no other service one', () => {
  assert.ok(bilibili, 'Bilibili is a built-in service');
  assert.equal(bilibili.homeURL, 'https://m.bilibili.com/');
  assert.ok(bilibili.appIdentity, 'Bilibili has an app identity');
  assert.equal(bilibili.appIdentity.bridge, 'bilibili-bridge');
  for (const service of catalog.filter((s) => s.id !== 'bilibili')) {
    assert.equal(service.appIdentity, undefined, `${service.id} must keep the Safari identity`);
  }
});

test("Bilibili's user agent says it is the official iPhone app, not Safari", () => {
  const userAgent = appUserAgent();
  assert.equal(pageSeesApp(userAgent), true, 'pages test /BiliApp|BiliComic/i');
  assert.match(userAgent, / BiliApp\/\d+ /);
  assert.match(userAgent, / mobi_app\/iphone /);
  assert.match(userAgent, / build\/\d+ /);
  assert.match(userAgent, / os\/ios /);
  assert.match(userAgent, / osVer\/18\.5 /);
  assert.match(userAgent, / c_locale\/zh-Hans_CN /);
  // A native app's web view has no Safari version or Safari token.
  assert.doesNotMatch(userAgent, /Version\/|Safari\//);
  assert.doesNotMatch(userAgent, /\{[a-zA-Z]+\}/, 'every placeholder is filled');

  const iPad = appUserAgent({ model: 'iPad', device: 'ipad' });
  assert.match(iPad, / mobi_app\/ipad /);
  assert.match(iPad, / model\/iPad /);

  // Other services keep presenting Safari.
  assert.equal(pageSeesApp(safariUserAgent), false);
  assert.match(safariUserAgent, /Safari\/604\.1$/);
});

test('Bilibili pages find the app bridge where the iOS app puts it', () => {
  const page = makeBilibiliPage();
  const client = new BiliPage(page);
  assert.equal(client.inApp, true);
  assert.ok(client.bridge, 'window.biliInject exists');
  assert.equal(typeof client.bridge.postMessage, 'function');
});

test('global.getAllSupport lists what SocBlock answers, and leaves native requests to the web', async () => {
  const client = new BiliPage(makeBilibiliPage());
  const supported = await client.ask('global.getAllSupport');
  assert.ok(Array.isArray(supported));
  for (const method of ['global.getAllSupport', 'global.getContainerInfo', 'net.getCsrf', 'auth.getUserInfo', 'auth.login']) {
    assert.notEqual(supported.indexOf(method), -1, `${method} is supported`);
  }
  // Pages check this list before routing requests through the app.
  for (const method of ['net.request', 'net.requestV2', 'net.requestWithSign', 'net.uploadImage']) {
    assert.equal(supported.indexOf(method), -1, `${method} stays a normal web request`);
  }
});

test('global.getContainerInfo answers with the device values the app would give', async () => {
  const client = new BiliPage(makeBilibiliPage());
  const info = await client.ask('global.getContainerInfo');
  assert.equal(info.buvid, '0A1B2C3D-AAAA-BBBB-CCCC-0123456789ABinfoc', 'buvid comes from the buvid3 cookie');
  assert.equal(info.local_id, info.buvid);
  assert.equal(info.fingerprint, 'fp-0099');
  assert.match(info.build, /^\d+$/);
  assert.equal(info.build, /build\/(\d+)/.exec(appUserAgent())[1], 'build matches the user agent');
  assert.equal(decodeURIComponent(info.deviceName), 'iPhone');
  assert.equal(info.modelName, 'iPhone');
  assert.equal(info.mobiApp, 'iphone');
  assert.equal(info.platform, 'ios');
  assert.equal(info.osVersion, '18.5');
  assert.doesNotMatch(JSON.stringify(info), /secret/, 'the sign-in cookie is not handed out');
});

test('net.getCsrf returns the bili_jct cookie, as the app does', async () => {
  const client = new BiliPage(makeBilibiliPage());
  assert.deepEqual(await client.ask('net.getCsrf'), { csrf: 'csrf-token-42' });
});

test('auth.getUserInfo reports the signed-in account from the web API', async () => {
  const requests = [];
  const signedIn = async (url, options) => {
    requests.push({ url, options });
    return { json: async () => ({ code: 0, data: { isLogin: true, mid: 42, face: 'https://i0.hdslb.com/face.jpg', uname: 'viewer' } }) };
  };
  const client = new BiliPage(makeBilibiliPage({ fetch: signedIn }));
  assert.deepEqual(await client.ask('auth.getUserInfo', { type: 'default' }), {
    state: 1,
    mid: 42,
    face: 'https://i0.hdslb.com/face.jpg',
    userName: 'viewer'
  });
  assert.equal(requests[0].url, 'https://api.bilibili.com/x/web-interface/nav');
  assert.equal(requests[0].options.credentials, 'include');

  const signedOut = async () => ({ json: async () => ({ code: -101, data: { isLogin: false } }) });
  assert.deepEqual(await new BiliPage(makeBilibiliPage({ fetch: signedOut })).ask('auth.getUserInfo'), { state: 0 });

  const offline = async () => {
    throw new Error('offline');
  };
  assert.deepEqual(await new BiliPage(makeBilibiliPage({ fetch: offline })).ask('auth.getUserInfo'), { state: 0 });
});

test('auth.login opens the web sign-in page and returns to the page afterwards', async () => {
  const page = makeBilibiliPage({ href: 'https://m.bilibili.com/opus/123' });
  const client = new BiliPage(page);
  client.call('auth.login', { type: 'default', callbackUrl: 'https://m.bilibili.com/opus/123' });
  await page.settle();
  assert.equal(
    page.location.href,
    'https://passport.bilibili.com/h5-app/passport/login?gourl=' + encodeURIComponent('https://m.bilibili.com/opus/123')
  );
});

test('the Android-style message (one JSON string) is understood too', async () => {
  const client = new BiliPage(makeBilibiliPage());
  assert.deepEqual(await client.ask('net.getCsrf', {}, { android: true }), { csrf: 'csrf-token-42' });
});

test('calls the app would not know stay unanswered', async () => {
  const client = new BiliPage(makeBilibiliPage());
  assert.equal(await client.ask('net.request', { url: '/x/whatever' }), undefined);
  assert.equal(await client.ask('ability.somethingNew'), undefined);
});

test('the bridge is only installed on Bilibili, and only once', () => {
  const elsewhere = makeBilibiliPage({ href: 'https://www.instagram.com/' });
  assert.equal(elsewhere.window.biliInject, undefined);
  const lookalike = makeBilibiliPage({ href: 'https://bilibili.com.example.net/' });
  assert.equal(lookalike.window.biliInject, undefined);
  const shortLink = makeBilibiliPage({ href: 'https://b23.tv/abc' });
  assert.ok(shortLink.window.biliInject);

  const page = makeBilibiliPage();
  const first = page.window.biliInject;
  vm.runInContext(bridgeScript, page.context);
  assert.equal(page.window.biliInject, first);
});

test('app links in the catalog turn into Bilibili web pages', () => {
  // Mirrors AppLinkRewriter.webURL(for:).
  function webURL(link) {
    for (const rule of bilibili.appIdentity.schemeRewrites) {
      const regex = new RegExp(rule.pattern);
      const found = regex.exec(link);
      if (!found) continue;
      let candidate;
      if (rule.queryParameter) {
        candidate = new URL(link).searchParams.get(rule.queryParameter);
      } else {
        candidate = rule.template.replace(/\$(\d)/g, (_, n) => found[Number(n)] ?? '');
      }
      if (candidate && /^https?:\/\/[^/]/.test(candidate)) return candidate;
    }
    return null;
  }

  assert.equal(webURL('bilibili://video/BV1xx411c7mD'), 'https://m.bilibili.com/video/BV1xx411c7mD');
  assert.equal(webURL('bilibili://video/170001?page=2'), 'https://m.bilibili.com/video/av170001');
  assert.equal(webURL('bilibili://space/2'), 'https://m.bilibili.com/space/2');
  assert.equal(webURL('bilibili://opus/detail/9876'), 'https://m.bilibili.com/opus/9876');
  assert.equal(webURL('bilibili://pgc/season/ep/321'), 'https://m.bilibili.com/bangumi/play/ep321');
  assert.equal(webURL('bilibili://search?keyword=%E9%9F%B3%E4%B9%90'), 'https://m.bilibili.com/search?keyword=%E9%9F%B3%E4%B9%90');
  assert.equal(
    webURL('bilibili://browser?url=' + encodeURIComponent('https://www.bilibili.com/blackboard/activity.html')),
    'https://www.bilibili.com/blackboard/activity.html'
  );
  assert.equal(webURL('bilibili://browser?url=' + encodeURIComponent('javascript:alert(1)')), null);
  assert.equal(webURL('bilibili://root'), 'https://m.bilibili.com/');
  assert.equal(webURL('instagram://user?username=x'), null);
  for (const rule of bilibili.appIdentity.schemeRewrites) {
    assert.ok(rule.template || rule.queryParameter, `${rule.pattern} has a target`);
  }
});
