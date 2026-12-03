/*
 * SocBlock in-page guard.
 *
 * Injected at document start into the main frame of every page the in-app
 * browser loads. The native side prepends `window.__socblockConfig`:
 *   { zones: [{ id, hosts: [domain], patterns: [regex], selectors: [css] }] }
 *
 * The guard
 *   1. hides entry points (CSS selectors) of zones that belong to this site,
 *   2. stops taps on links that lead into a restricted zone ("tap"),
 *   3. reports single-page-app route changes into a restricted zone ("route"),
 *   4. stops window.open() into a restricted zone ("tap").
 * The native side also checks every real navigation and URL change, so this
 * script is a first line of defence, not the only one.
 */
(function () {
  'use strict';

  if (window.__socblock) {
    return;
  }

  var config = window.__socblockConfig || { zones: [] };
  var zones = [];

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

  // 1. Hide entry points that belong to this site only.
  function buildCSS() {
    var rules = [];
    zones.forEach(function (zone) {
      if (!hostMatches(window.location.hostname, zone.hosts)) {
        return;
      }
      zone.selectors.forEach(function (selector) {
        // One rule per selector: an unsupported selector drops only its own rule.
        rules.push(selector + ' { display: none !important; }');
      });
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

  window.__socblock = { match: match, css: css };
})();
