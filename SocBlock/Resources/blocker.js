/*
 * SocBlock in-page guard.
 *
 * Injected at document start into the main frame of every page the in-app
 * browser loads. The native side prepends `window.__socblockConfig`:
 *   { zones: [{ id, hosts: [domain], patterns: [regex], selectors: [css] }],
 *     filters: [{ id, kind, hosts: [domain], selectors: [css], item: css, patterns: [regex] }] }
 *
 * The guard
 *   1. hides entry points (CSS selectors) of zones that belong to this site,
 *   2. stops taps on links that lead into a restricted zone ("tap"),
 *   3. reports single-page-app route changes into a restricted zone ("route"),
 *   4. stops window.open() into a restricted zone ("tap"),
 *   5. hides feed items such as ads and suggested posts, and reports how many
 *      it hid per kind ("filtered").
 * The native side also checks every real navigation and URL change, so this
 * script is a first line of defence, not the only one.
 */
(function () {
  'use strict';

  if (window.__socblock) {
    return;
  }

  var config = window.__socblockConfig || { zones: [], filters: [] };
  var zones = [];
  var filters = [];

  function lower(value) {
    return String(value).toLowerCase();
  }

  (config.zones || []).forEach(function (zone) {
    var regexes = [];
    (zone.patterns || []).forEach(function (pattern) {
      try {
        regexes.push(new RegExp(pattern, 'i'));
      } catch (error) {
        // Ignore a pattern this engine cannot compile; the native side still checks it.
      }
    });
    if (regexes.length > 0) {
      zones.push({
        id: String(zone.id),
        hosts: (zone.hosts || []).map(lower),
        regexes: regexes,
        selectors: zone.selectors || []
      });
    }
  });

  (config.filters || []).forEach(function (filter) {
    var regexes = [];
    (filter.patterns || []).forEach(function (pattern) {
      try {
        regexes.push(new RegExp(pattern, 'i'));
      } catch (error) {
        // Ignore a pattern this engine cannot compile.
      }
    });
    filters.push({
      id: String(filter.id),
      kind: String(filter.kind || 'other'),
      hosts: (filter.hosts || []).map(lower),
      selectors: filter.selectors || [],
      item: regexes.length > 0 ? String(filter.item || '') : '',
      regexes: regexes
    });
  });

  function hostMatches(host, hosts) {
    host = lower(host);
    for (var i = 0; i < hosts.length; i++) {
      var domain = hosts[i];
      if (host === domain) {
        return true;
      }
      var suffix = '.' + domain;
      if (host.length > suffix.length && host.slice(-suffix.length) === suffix) {
        return true;
      }
    }
    return false;
  }

  function resolve(href) {
    try {
      return new URL(String(href), window.location.href);
    } catch (error) {
      return null;
    }
  }

  function match(href) {
    var url = resolve(href);
    if (!url || (url.protocol !== 'http:' && url.protocol !== 'https:')) {
      return null;
    }
    var path = url.pathname || '/';
    for (var i = 0; i < zones.length; i++) {
      var zone = zones[i];
      if (!hostMatches(url.hostname, zone.hosts)) {
        continue;
      }
      for (var j = 0; j < zone.regexes.length; j++) {
        if (zone.regexes[j].test(path)) {
          return zone.id;
        }
      }
    }
    return null;
  }

  function report(kind, zone, href) {
    var url = resolve(href);
    try {
      window.webkit.messageHandlers.socblock.postMessage({
        kind: kind,
        zone: zone,
        url: url ? url.href : String(href)
      });
    } catch (error) {
      // Not running inside SocBlock (for example in tests without a bridge).
    }
  }

  // Feed filters that belong to this site.
  var localFilters = filters.filter(function (filter) {
    return hostMatches(window.location.hostname, filter.hosts);
  });

  // 1. Hide entry points that belong to this site only, and filtered elements
  //    that can be named with a selector, before they ever show.
  function buildCSS() {
    var rules = [];
    function hide(selector) {
      // One rule per selector: an unsupported selector drops only its own rule.
      rules.push(selector + ' { display: none !important; }');
    }
    zones.forEach(function (zone) {
      if (hostMatches(window.location.hostname, zone.hosts)) {
        zone.selectors.forEach(hide);
      }
    });
    localFilters.forEach(function (filter) {
      filter.selectors.forEach(hide);
    });
    return rules.join('\n');
  }

  var css = buildCSS();

  function ensureStyle() {
    if (!css || document.getElementById('socblock-style')) {
      return;
    }
    var parent = document.head || document.documentElement;
    if (!parent) {
      return;
    }
    var style = document.createElement('style');
    style.id = 'socblock-style';
    style.textContent = css;
    parent.appendChild(style);
  }

  ensureStyle();
  if (css) {
    document.addEventListener('DOMContentLoaded', ensureStyle);
    // Single-page apps sometimes rebuild <head>; put the style back if it goes.
    window.setInterval(ensureStyle, 1000);
  }

  // 2. Stop taps on links into a restricted zone before the page reacts.
  function onClick(event) {
    var target = event.target;
    if (target && target.nodeType !== 1) {
      target = target.parentElement;
    }
    if (!target || typeof target.closest !== 'function') {
      return;
    }
    var anchor = target.closest('a[href]');
    if (!anchor) {
      return;
    }
    var zone = match(anchor.href);
    if (!zone) {
      return;
    }
    event.preventDefault();
    event.stopImmediatePropagation();
    report('tap', zone, anchor.href);
  }

  window.addEventListener('click', onClick, true);

  // 3. Report route changes made with the History API.
  function wrapHistory(name) {
    var original = window.history && window.history[name];
    if (typeof original !== 'function') {
      return;
    }
    window.history[name] = function (state, title, url) {
      var result = original.apply(this, arguments);
      if (url !== undefined && url !== null) {
        var zone = match(url);
        if (zone) {
          report('route', zone, url);
        }
      }
      return result;
    };
  }

  wrapHistory('pushState');
  wrapHistory('replaceState');

  window.addEventListener('popstate', function () {
    var zone = match(window.location.href);
    if (zone) {
      report('route', zone, window.location.href);
    }
  });

  // 4. Stop pop-up windows into a restricted zone.
  var originalOpen = window.open;
  if (typeof originalOpen === 'function') {
    window.open = function (url) {
      if (url) {
        var zone = match(url);
        if (zone) {
          report('tap', zone, url);
          return null;
        }
      }
      return originalOpen.apply(window, arguments);
    };
  }

  var initialZone = match(window.location.href);
  if (initialZone) {
    report('route', initialZone, window.location.href);
  }

  // 5. Feed filters: hide ads, suggested posts and similar items.
  var HIDDEN = 'data-socblock-hidden';
  var MAX_LINES = 16;
  var counts = {};
  var countsChanged = false;
  var scanTimer = null;
  // Identifies this document, so the native side can add up counts across pages.
  var documentID = String(Date.now()) + '-' + String(Math.random()).slice(2, 10);

  function hideElement(element, filter) {
    if (!element || typeof element.getAttribute !== 'function' || element.getAttribute(HIDDEN)) {
      return;
    }
    element.setAttribute(HIDDEN, filter.kind);
    if (element.style && typeof element.style.setProperty === 'function') {
      element.style.setProperty('display', 'none', 'important');
    }
    counts[filter.kind] = (counts[filter.kind] || 0) + 1;
    countsChanged = true;
  }

  // The first lines of visible text, trimmed and without empty lines.
  function firstLines(element) {
    var text = element.innerText;
    if (typeof text !== 'string') {
      text = element.textContent || '';
    }
    var lines = text.split('\n');
    var result = [];
    for (var i = 0; i < lines.length && result.length < MAX_LINES; i++) {
      var line = lines[i].trim();
      if (line) {
        result.push(line);
      }
    }
    return result;
  }

  function matchesText(element, filter) {
    var lines = firstLines(element);
    for (var i = 0; i < lines.length; i++) {
      for (var j = 0; j < filter.regexes.length; j++) {
        if (filter.regexes[j].test(lines[i])) {
          return true;
        }
      }
    }
    return false;
  }

  function query(selector) {
    try {
      return document.querySelectorAll(selector) || [];
    } catch (error) {
      return [];
    }
  }

  function scan() {
    scanTimer = null;
    localFilters.forEach(function (filter) {
      filter.selectors.forEach(function (selector) {
        var found = query(selector);
        for (var i = 0; i < found.length; i++) {
          hideElement(found[i], filter);
        }
      });
      if (!filter.item) {
        return;
      }
      var items = query(filter.item);
      // Per filter: several filters can look at the same items.
      var seenKey = '__socblockLength_' + filter.id;
      for (var j = 0; j < items.length; j++) {
        var item = items[j];
        if (item.getAttribute && item.getAttribute(HIDDEN)) {
          continue;
        }
        // Feeds fill items in gradually; look again only when the text changed.
        var length = (item.textContent || '').length;
        if (item[seenKey] === length) {
          continue;
        }
        item[seenKey] = length;
        if (matchesText(item, filter)) {
          hideElement(item, filter);
        }
      }
    });
    if (countsChanged) {
      countsChanged = false;
      try {
        window.webkit.messageHandlers.socblock.postMessage({
          kind: 'filtered',
          document: documentID,
          counts: counts
        });
      } catch (error) {
        // Not running inside SocBlock.
      }
    }
  }

  function scheduleScan() {
    if (scanTimer === null) {
      scanTimer = window.setTimeout(scan, 300);
    }
  }

  if (localFilters.length > 0) {
    if (typeof window.MutationObserver === 'function') {
      var observer = new window.MutationObserver(scheduleScan);
      var observe = function () {
        var root = document.documentElement || document.body;
        if (root) {
          observer.observe(root, { childList: true, subtree: true, characterData: true });
        }
      };
      observe();
      document.addEventListener('DOMContentLoaded', function () {
        observe();
        scheduleScan();
      });
    }
    // A slow safety net in case a page changes without DOM mutations we see.
    window.setInterval(scan, 2500);
    scheduleScan();
  }

  window.__socblock = { match: match, css: css, scan: scan, counts: counts };
})();
