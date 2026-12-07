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
function configFrom({ onlyEnabled = false, selectors = true, filters = false } = {}) {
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
    ),
    filters: filters
      ? catalog.flatMap((service) =>
          (service.filters || [])
            .filter((filter) => filter.isEnabled)
            .map((filter) => ({
              id: filter.id,
              kind: filter.kind,
              hosts: service.hosts,
              selectors: filter.selectors,
              item: filter.textPatterns.length > 0 ? filter.itemSelector : '',
              patterns: filter.textPatterns
            }))
        )
      : []
  };
}

// A fake element for feed-filter tests: visible text, attributes and style.
function element(text, extra = {}) {
  const attributes = {};
  const style = {};
  return {
    innerText: text,
    textContent: text.replace(/\n/g, ''),
    getAttribute: (name) => (name in attributes ? attributes[name] : null),
    setAttribute: (name, value) => {
      attributes[name] = String(value);
    },
    style: {
      setProperty: (name, value, priority) => {
        style[name] = `${value}${priority ? ' !' + priority : ''}`;
      }
    },
    get hiddenAs() {
      return attributes['data-socblock-hidden'] || null;
    },
    get display() {
      return style.display || null;
    },
    ...extra
  };
}

// A minimal browser-like global: location, history, document, window.open and
// the WebKit message bridge. Enough for the guard; not a DOM implementation.
// `dom` maps a CSS selector to the fake elements it finds.
function makePage(href, config = configFrom(), dom = {}) {
  const messages = [];
  const listeners = {};
  const elements = {};
  const historyCalls = [];
  const opened = [];
  const timers = [];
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
    querySelectorAll: (selector) => dom[selector] || [],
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
    setTimeout(callback) {
      timers.push(callback);
      return timers.length;
    },
    open(url) {
      opened.push(url);
      return {};
    }
  };
  page.window = page;

  function runTimers() {
    while (timers.length > 0) timers.shift()();
  }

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

  return {
    page,
    messages,
    historyCalls,
    opened,
    elements,
    click,
    runTimers,
    dom,
    match: (u) => page.__socblock.match(u)
  };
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

// Bilibili was added in 2.0; its zone sits with the others.
test('Bilibili rankings are a zone; videos, spaces and search stay open', () => {
  const { match } = makePage('https://example.com/');
  assert.equal(match('https://m.bilibili.com/ranking'), 'bilibili.ranking');
  assert.equal(match('https://m.bilibili.com/ranking/36'), 'bilibili.ranking');
  assert.equal(match('https://www.bilibili.com/v/popular/all'), 'bilibili.ranking');
  assert.equal(match('https://m.bilibili.com/'), null);
  assert.equal(match('https://m.bilibili.com/video/BV1xx411c7mD'), null);
  assert.equal(match('https://m.bilibili.com/space/2'), null);
  assert.equal(match('https://m.bilibili.com/search?keyword=swift'), null);
  assert.equal(match('https://m.bilibili.com/rankingsomething'), null);
});

test('catalog feed filters have every field the Swift decoder needs', () => {
  const keys = ['id', 'name', 'detail', 'kind', 'selectors', 'itemSelector', 'textPatterns', 'isEnabled'];
  const kinds = new Set(['ads', 'suggested', 'reels', 'prompts']);
  const ids = new Set();
  for (const service of catalog) {
    assert.ok(Array.isArray(service.filters), `${service.id} has no filters array`);
    for (const filter of service.filters) {
      for (const key of keys) assert.ok(key in filter, `${filter.id} is missing ${key}`);
      assert.ok(kinds.has(filter.kind), `${filter.id} has unknown kind ${filter.kind}`);
      assert.ok(!ids.has(filter.id), `duplicate filter id ${filter.id}`);
      ids.add(filter.id);
      assert.ok(filter.selectors.length > 0 || filter.textPatterns.length > 0, `${filter.id} hides nothing`);
      if (filter.textPatterns.length > 0) assert.ok(filter.itemSelector, `${filter.id} has patterns but no items`);
      for (const pattern of filter.textPatterns) assert.doesNotThrow(() => new RegExp(pattern, 'i'), pattern);
    }
  }
});

test('feed filters hide ads, suggested posts and feed reels, and report counts per kind', () => {
  const post = element('alice\n•\n2h\nA walk by the sea');
  const ad = element('somebrand\nSponsored\nShop now');
  const suggested = element('bob\nSuggested for you\nNice view');
  const following = element('carol\n3h\nFollow up on yesterday');
  const reel = element('dave\nOriginal audio');
  const dom = {
    article: [post, ad, suggested, following, reel],
    'article:has(a[href*="/reel/"])': [reel]
  };
  const page = makePage('https://www.instagram.com/', configFrom({ filters: true }), dom);

  // Selectors are hidden by CSS before the page paints.
  const css = page.elements['socblock-style'].textContent;
  assert.match(css, /article:has\(a\[href\*="\/reel\/"\]\) \{ display: none !important; \}/);
  assert.match(css, /a\[href\*="applink\.instagram\.com"\]/);

  page.runTimers();
  assert.equal(post.hiddenAs, null);
  assert.equal(following.hiddenAs, null, '"Follow up" is not a Follow button');
  assert.equal(ad.hiddenAs, 'ads');
  assert.equal(ad.display, 'none !important');
  assert.equal(suggested.hiddenAs, 'suggested');
  assert.equal(reel.hiddenAs, 'reels');

  const reports = page.messages.filter((m) => m.kind === 'filtered');
  assert.equal(reports.length, 1);
  assert.deepEqual(reports[0].counts, { ads: 1, suggested: 1, reels: 1 });
  assert.equal(typeof reports[0].document, 'string');

  // A second scan finds nothing new and stays quiet.
  page.page.__socblock.scan();
  assert.equal(page.messages.filter((m) => m.kind === 'filtered').length, 1);
});

test('feed items are checked again when their text fills in', () => {
  const late = element('');
  const page = makePage('https://www.instagram.com/', configFrom({ filters: true }), { article: [late] });
  page.runTimers();
  assert.equal(late.hiddenAs, null);

  late.innerText = 'brand\nSponsored';
  late.textContent = 'brandSponsored';
  page.page.__socblock.scan();
  assert.equal(late.hiddenAs, 'ads');
});

test('feed filters stay on their own site and can be left out', () => {
  const ad = element('brand\nSponsored');
  const other = makePage('https://example.com/', configFrom({ filters: true }), { article: [ad] });
  other.runTimers();
  assert.equal(ad.hiddenAs, null);
  assert.equal(other.elements['socblock-style'], undefined);

  const off = makePage('https://www.instagram.com/', configFrom({ filters: false }), { article: [ad] });
  off.runTimers();
  assert.equal(ad.hiddenAs, null);
});

test('Bilibili open-app buttons are hidden, other buttons are not', () => {
  const openInApp = element('App内打开');
  const watchInApp = element('打开App，看高清视频');
  const signIn = element('登录');
  const itemSelector = catalog.find((s) => s.id === 'bilibili').filters[0].itemSelector;
  const page = makePage('https://m.bilibili.com/video/BV1xx411c7mD', configFrom({ filters: true }), {
    [itemSelector]: [openInApp, watchInApp, signIn]
  });
  page.runTimers();
  assert.equal(openInApp.hiddenAs, 'prompts');
  assert.equal(watchInApp.hiddenAs, 'prompts');
  assert.equal(signIn.hiddenAs, null);
  assert.match(page.elements['socblock-style'].textContent, /\.open-app-img \{ display: none !important; \}/);
});

test('promoted posts on X and Reddit are hidden', () => {
  const promoted = element('Some Brand\n@brand\nAd\nTry it today');
  const tweet = element('Friend\n@friend\n·\n2h\nAd hoc plans tonight');
  const x = makePage('https://x.com/home', configFrom({ filters: true }), {
    '[data-testid="cellInnerDiv"]': [promoted, tweet]
  });
  x.runTimers();
  assert.equal(promoted.hiddenAs, 'ads');
  assert.equal(tweet.hiddenAs, null);

  const adPost = element('Promoted');
  const reddit = makePage('https://www.reddit.com/', configFrom({ filters: true }), {
    'shreddit-ad-post': [adPost]
  });
  reddit.runTimers();
  assert.equal(adPost.hiddenAs, 'ads');
});
