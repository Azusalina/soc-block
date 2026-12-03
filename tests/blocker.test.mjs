// Tests for the in-page guard (SocBlock/Resources/blocker.js) and the built-in
// catalog (SocBlock/Resources/catalog.json). Run with: node --test tests/
import { test } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';

const script = fs.readFileSync(new URL('../SocBlock/Resources/blocker.js', import.meta.url), 'utf8');
const catalog = JSON.parse(
  fs.readFileSync(new URL('../SocBlock/Resources/catalog.json', import.meta.url), 'utf8')
);

// Mirrors RuleEngine.userScriptSource on the native side.
function configFrom({ onlyEnabled = false, selectors = true } = {}) {
  return {
    zones: catalog.flatMap((service) =>
      service.zones
        .filter((zone) => !onlyEnabled || zone.isEnabled)
        .map((zone) => ({
          id: zone.id,
          hosts: service.hosts,
          patterns: zone.pathPatterns,
          selectors: selectors ? zone.hideSelectors : []
        }))
    )
  };
}

// A minimal browser-like global: location, history, document, window.open and
// the WebKit message bridge. Enough for the guard; not a DOM implementation.
function makePage(href, config = configFrom()) {
  const messages = [];
  const listeners = {};
  const elements = {};
  const historyCalls = [];
  const opened = [];
  const location = new URL(href);

  const document = {
    head: {
      appendChild(element) {
        elements[element.id] = element;
      }
    },
    documentElement: {},
    getElementById: (id) => elements[id] || null,
    createElement: (tag) => ({ tag, id: '', textContent: '' }),
    addEventListener() {}
  };

  const history = {
    pushState(state, title, url) {
      historyCalls.push(['pushState', url]);
      if (url != null) location.href = new URL(url, location.href).href;
    },
    replaceState(state, title, url) {
      historyCalls.push(['replaceState', url]);
      if (url != null) location.href = new URL(url, location.href).href;
    }
  };

  const page = {
    location,
    history,
    document,
    URL,
    __socblockConfig: config,
    // Copy across the realm boundary, like WebKit's structured message bridge does.
    webkit: { messageHandlers: { socblock: { postMessage: (message) => messages.push(JSON.parse(JSON.stringify(message))) } } },
    addEventListener(type, listener) {
      (listeners[type] ||= []).push(listener);
    },
    setInterval() {},
    open(url) {
      opened.push(url);
      return {};
    }
  };
  page.window = page;

  const context = vm.createContext(page);
  vm.runInContext(script, context);

  function click(linkHref) {
    const anchor = {
      nodeType: 1,
      href: new URL(linkHref, location.href).href,
      closest() {
        return this;
      }
    };
    const event = {
      target: anchor,
      defaultPrevented: false,
      stopped: false,
      preventDefault() {
        this.defaultPrevented = true;
      },
      stopImmediatePropagation() {
        this.stopped = true;
      }
    };
    for (const listener of listeners.click || []) listener(event);
    return event;
  }

  return { page, messages, historyCalls, opened, elements, click, match: (u) => page.__socblock.match(u) };
}

const cases = [
  ['https://m.youtube.com/shorts/abc123', 'youtube.shorts'],
  ['https://www.youtube.com/shorts', 'youtube.shorts'],
  ['https://m.youtube.com/@somechannel/shorts', 'youtube.shorts'],
  ['https://m.youtube.com/channel/UC123/shorts', 'youtube.shorts'],
  ['https://m.youtube.com/watch?v=abc123', null],
  ['https://m.youtube.com/@somechannel/videos', null],
  ['https://m.youtube.com/feed/subscriptions', null],
  ['https://youtube.com.example.net/shorts/x', null],
  ['https://notyoutube.com/shorts/x', null],
  ['https://www.instagram.com/reels/', 'instagram.reels'],
  ['https://www.instagram.com/reels/C0ffee/', 'instagram.reels'],
  ['https://www.instagram.com/reel/C0ffee/', 'instagram.reels'],
  ['https://www.instagram.com/someone/reels/', 'instagram.reels'],
  ['https://www.instagram.com/someone/reel/C0ffee/', 'instagram.reels'],
  ['https://www.instagram.com/someone/', null],
  ['https://www.instagram.com/direct/inbox/', null],
  ['https://www.instagram.com/direct/t/12345/', null],
  ['https://www.instagram.com/p/C0ffee/', null],
  ['https://www.instagram.com/explore/', 'instagram.explore'],
  ['https://www.instagram.com/explore/search/', null],
  ['https://www.threads.com/search', 'threads.search'],
  ['https://www.threads.net/search?q=swift', 'threads.search'],
  ['https://www.threads.com/@someone', null],
  ['https://m.facebook.com/reel/123', 'facebook.reels'],
  ['https://www.facebook.com/reels/', 'facebook.reels'],
  ['https://m.facebook.com/watch/', 'facebook.watch'],
  ['https://m.facebook.com/watch?v=1', 'facebook.watch'],
  ['https://m.facebook.com/messages/', null],
  ['https://x.com/explore', 'x.explore'],
  ['https://x.com/explore/tabs/trending', 'x.explore'],
  ['https://twitter.com/i/trends', 'x.explore'],
  ['https://x.com/home', null],
  ['https://x.com/messages', null],
  ['https://www.reddit.com/r/popular/', 'reddit.popular'],
  ['https://old.reddit.com/r/all', 'reddit.popular'],
  ['https://www.reddit.com/r/allergies/', null],
  ['https://www.reddit.com/r/swift/', null],
  ['sms:+15550100', null],
  ['tel:+15550100', null]
];

test('every catalog URL rule matches the expected zone', () => {
  const { match } = makePage('https://example.com/');
  for (const [url, expected] of cases) {
    assert.equal(match(url), expected, url);
  }
});

test('disabled zones are not part of the default config', () => {
  const { match } = makePage('https://example.com/', configFrom({ onlyEnabled: true }));
  assert.equal(match('https://www.instagram.com/reels/'), 'instagram.reels');
  assert.equal(match('https://www.instagram.com/explore/'), null);
  assert.equal(match('https://www.threads.com/search'), null);
});

test('catalog entries have every field the Swift decoder needs', () => {
  const serviceKeys = ['id', 'name', 'symbol', 'homeURL', 'hosts', 'blockMessage', 'isEnabled', 'isCustom', 'zones'];
  const zoneKeys = ['id', 'name', 'detail', 'pathPatterns', 'hideSelectors', 'isEnabled', 'isCustom'];
  const zoneIDs = new Set();
  const { match } = makePage('https://example.com/');
  for (const service of catalog) {
    for (const key of serviceKeys) assert.ok(key in service, `${service.id} is missing ${key}`);
    assert.equal(match(service.homeURL), null, `${service.id} home page must not be restricted`);
    assert.ok(new URL(service.homeURL).protocol === 'https:', `${service.id} home must be https`);
    for (const zone of service.zones) {
      for (const key of zoneKeys) assert.ok(key in zone, `${zone.id} is missing ${key}`);
      assert.ok(!zoneIDs.has(zone.id), `duplicate zone id ${zone.id}`);
      zoneIDs.add(zone.id);
      for (const pattern of zone.pathPatterns) assert.doesNotThrow(() => new RegExp(pattern, 'i'), pattern);
    }
  }
});

test('entry-point CSS only applies to the site the zone belongs to', () => {
  const youtube = makePage('https://m.youtube.com/');
  const youtubeCSS = youtube.elements['socblock-style'].textContent;
  assert.match(youtubeCSS, /ytm-reel-shelf-renderer \{ display: none !important; \}/);
  assert.doesNotMatch(youtubeCSS, /reels/);

  const instagram = makePage('https://www.instagram.com/');
  const instagramCSS = instagram.elements['socblock-style'].textContent;
  assert.match(instagramCSS, /a\[href="\/reels\/"\]/);
  assert.doesNotMatch(instagramCSS, /ytm-/);

  const other = makePage('https://example.com/');
  assert.equal(other.elements['socblock-style'], undefined);

  const noSelectors = makePage('https://m.youtube.com/', configFrom({ selectors: false }));
  assert.equal(noSelectors.elements['socblock-style'], undefined);
});

test('a tap on a restricted link is stopped and reported', () => {
  const page = makePage('https://www.instagram.com/');
  const blocked = page.click('/reels/');
  assert.equal(blocked.defaultPrevented, true);
  assert.equal(blocked.stopped, true);
  assert.deepEqual(page.messages, [
    { kind: 'tap', zone: 'instagram.reels', url: 'https://www.instagram.com/reels/' }
  ]);

  const allowed = page.click('/direct/inbox/');
  assert.equal(allowed.defaultPrevented, false);
  assert.equal(page.messages.length, 1);
});

test('a History API route into a restricted zone is reported, others are not', () => {
  const page = makePage('https://www.instagram.com/');
  page.page.history.pushState({}, '', '/p/C0ffee/');
  assert.equal(page.messages.length, 0);
  page.page.history.pushState({}, '', '/reels/C0ffee/');
  assert.deepEqual(page.messages, [
    { kind: 'route', zone: 'instagram.reels', url: 'https://www.instagram.com/reels/C0ffee/' }
  ]);
  page.page.history.replaceState({}, '', '/someone/reels/');
  assert.equal(page.messages.length, 2);
  // The page's own history call still runs, so the app's router stays consistent.
  assert.deepEqual(page.historyCalls.map((call) => call[1]), ['/p/C0ffee/', '/reels/C0ffee/', '/someone/reels/']);
});

test('window.open into a restricted zone is stopped', () => {
  const page = makePage('https://www.instagram.com/');
  assert.equal(page.page.open('https://m.youtube.com/shorts/x'), null);
  assert.deepEqual(page.messages, [
    { kind: 'tap', zone: 'youtube.shorts', url: 'https://m.youtube.com/shorts/x' }
  ]);
  assert.deepEqual(page.page.open('https://example.com/'), {});
  assert.deepEqual(page.opened, ['https://example.com/']);
});

test('a page that starts in a restricted zone is reported once', () => {
  const page = makePage('https://m.youtube.com/shorts/abc');
  assert.deepEqual(page.messages, [
    { kind: 'route', zone: 'youtube.shorts', url: 'https://m.youtube.com/shorts/abc' }
  ]);
  // A second injection (for example a re-run user script) installs nothing new.
  vm.runInContext(script, vm.createContext(page.page));
  assert.equal(page.messages.length, 1);
});
