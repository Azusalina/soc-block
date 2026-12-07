/*
 * SocBlock app container for Bilibili.
 *
 * Bilibili's pages decide whether they run inside the official app in two ways:
 *   - the user agent contains "BiliApp" (`/BiliApp|BiliComic/i`), and
 *   - the app's JavaScript bridge exists: `window.biliInject`, or
 *     `window.webkit.messageHandlers.biliInject` on iOS.
 * SocBlock sends the app's user-agent tokens from the native side. This script
 * provides the bridge, so the pages find a working app container instead of a
 * web browser. It speaks the protocol of Bilibili's `js-bridge` client:
 *   page   -> biliInject.postMessage({ method, data: JSON.stringify({ ..., callbackId }) })
 *   bridge -> biliInject.biliCallbackReceived(callbackId, result)
 *
 * It answers only the calls the pages wait for, with values the page itself
 * already has (cookies, the web sign-in API), and leaves everything else
 * unanswered, as an app without that feature would.
 *
 * The native side prepends `window.__socblockAppHosts`, the registrable domains
 * this script may run on.
 */
(function () {
  'use strict';

  if (window.biliInject && window.biliInject.__socblock) {
    return;
  }

  var hosts = window.__socblockAppHosts || ['bilibili.com', 'b23.tv'];
  var host = String(window.location.hostname).toLowerCase();
  var onBilibili = hosts.some(function (domain) {
    domain = String(domain).toLowerCase();
    return host === domain || host.slice(-(domain.length + 1)) === '.' + domain;
  });
  if (!onBilibili) {
    return;
  }

  var userAgent = String(window.navigator && window.navigator.userAgent || '');

  function token(name) {
    var match = new RegExp('(?:^|\\s)' + name + '/(\\S+)').exec(userAgent);
    return match ? match[1] : '';
  }

  function cookie(name) {
    var parts = String(document.cookie || '').split(';');
    for (var i = 0; i < parts.length; i++) {
      var pair = parts[i].trim();
      var equals = pair.indexOf('=');
      if (equals > 0 && pair.slice(0, equals) === name) {
        try {
          return decodeURIComponent(pair.slice(equals + 1));
        } catch (error) {
          return pair.slice(equals + 1);
        }
      }
    }
    return '';
  }

  var bridge = { __socblock: true };

  // Methods SocBlock answers. `global.getAllSupport` tells the pages which ones
  // exist; pages check it before calling anything optional, such as native requests.
  var handlers = {
    'global.getAllSupport': function () {
      return Object.keys(handlers);
    },

    'global.getContainerInfo': function () {
      var buvid = cookie('buvid3');
      var model = token('model') || 'iPhone';
      return {
        appName: 'bilibili',
        mobiApp: token('mobi_app') || 'iphone',
        platform: 'ios',
        build: token('build'),
        osVersion: token('osVer'),
        buvid: buvid,
        localId: buvid,
        local_id: buvid,
        fingerprint: cookie('buvid_fp') || buvid,
        deviceName: encodeURIComponent(model),
        modelName: model,
        devicePlatform: model,
        network: 'WIFI',
        channel: 'AppStore'
      };
    },

    'net.getCsrf': function () {
      return { csrf: cookie('bili_jct') };
    },

    // `state` 0 means signed out, as in the app. The answer comes from the same
    // web API the site uses, with the page's own sign-in cookies.
    'auth.getUserInfo': function (data, reply) {
      if (typeof window.fetch !== 'function') {
        reply({ state: 0 });
        return;
      }
      window.fetch('https://api.bilibili.com/x/web-interface/nav', { credentials: 'include' })
        .then(function (response) {
          return response.json();
        })
        .then(function (json) {
          var info = json && json.data;
          if (info && info.isLogin) {
            reply({ state: 1, mid: info.mid, face: info.face, userName: info.uname });
          } else {
            reply({ state: 0 });
          }
        })
        .catch(function () {
          reply({ state: 0 });
        });
    },

    // The app shows its own sign-in screen; SocBlock opens the web one and
    // comes back to the page afterwards.
    'auth.login': function (data) {
      var back = (data && data.callbackUrl) || window.location.href;
      window.location.href = 'https://passport.bilibili.com/h5-app/passport/login?gourl=' +
        encodeURIComponent(back);
      return undefined;
    }
  };

  function parse(value) {
    if (typeof value !== 'string') {
      return value || {};
    }
    try {
      return JSON.parse(value) || {};
    } catch (error) {
      return {};
    }
  }

  function deliver(callbackId, result) {
    if (callbackId === undefined || callbackId === null || callbackId === '') {
      return;
    }
    window.setTimeout(function () {
      // The client keeps the bridge object as `BiliJsBridge.biliInject` and puts
      // its callback receiver on it.
      var target = (window.BiliJsBridge && window.BiliJsBridge.biliInject) || bridge;
      var receive = target.biliCallbackReceived || bridge.biliCallbackReceived;
      if (typeof receive === 'function') {
        receive.call(target, callbackId, result);
      }
    }, 0);
  }

  bridge.postMessage = function (message) {
    var call = parse(message);
    var data = parse(call.data);
    var handler = handlers[call.method];
    if (typeof handler !== 'function') {
      return;
    }
    var callbackId = data.callbackId;
    var answered = false;
    var reply = function (result) {
      if (!answered) {
        answered = true;
        deliver(callbackId, result);
      }
    };
    var result = handler(data, reply);
    if (result !== undefined) {
      reply(result);
    }
  };

  try {
    Object.defineProperty(window, 'biliInject', { value: bridge, configurable: true, writable: true });
  } catch (error) {
    window.biliInject = bridge;
  }

  window.__socblockBilibili = { handlers: handlers, bridge: bridge };
})();
