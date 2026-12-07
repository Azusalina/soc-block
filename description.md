# SocBlock — description

Detailed documentation for SocBlock. The [README](README.md) covers what it is and how to use it.

## Purpose and approach

iOS sandboxing means no app can change what happens inside another app. SocBlock can't remove Reels from the native Instagram app. Instead, it opens each chosen service's website in its own browser (WebKit) and enforces the rules there. The original apps are then hidden or removed, so SocBlock becomes the only way in. The app explains how in onboarding and in **Settings › Hide the original apps**.

This approach was chosen over Apple's Screen Time API (FamilyControls / ManagedSettings) for three reasons:

- Screen Time can lock a whole app, but not a feature inside it.
- It needs a paid developer account and Apple's approval of the Family Controls entitlement.
- It can't be used from an unsigned, sideloaded IPA.

### Reference: SocialLite

Version 2.0 was shaped by the iOS app SocialLite ("SocialLite-Block Reels&Shorts", Sociallite LLC). Its FAQ says that it "opens your social accounts inside our own app, using optimized versions that remove the addictive parts", and that, because iOS doesn't let any app change what happens inside another app, it uses Screen Time to block the native apps and redirect you into SocialLite when you open one. Its screenshots show Instagram running full screen inside SocialLite, with the site's own bottom bar and no Reels tab, rather than a browser window.

What SocBlock 2.0 takes from it:

- An opened app should feel like the app, not like a browser: full screen, no address or Back/Forward/Reload bar, the site's own tabs, swipe-back, pull-to-refresh, and the app staying where you left it when you switch away.
- Hide feed clutter (ads, suggested posts), not only whole sections.

What SocBlock leaves out:

- Native-app locking and redirection need the Family Controls entitlement, which an unsigned sideloaded IPA can't have, and the user had already deleted the native apps.

Sources: the [App Store listing](https://apps.apple.com/us/app/socialliteapp/id6757661674) and [sociallite.app](https://sociallite.app/) with its FAQ and "SocialLite vs screen-time blockers" pages, all read on 2026-12-07. The SocialLite binary wasn't analysed. Only its public pages were read, through REA's web-page inspection in headless Chromium.

## Features

- **App-like screen:** YouTube, Instagram, Threads, Facebook, X, Reddit and Bilibili are built in, and any website can be added. Each one opens full screen with no browser chrome (see "App-like screen" below).
- **App mode:** Bilibili is told it runs inside its own iOS app rather than a web browser (see "Bilibili app mode" below).
- **Feed filters:** hide ads, suggested posts, reels inside the feed, and "open the app" prompts, with no block screen. Each can be switched per app.
- **Sleep Mode:** the apps lock overnight on chosen nights, with wind-down and morning buffers and apps that stay open.
- **Hiding apps:** each app can be hidden from the Apps tab in Settings (**Show on Apps tab**) or by touching and holding it on the Apps tab.
- **Home Screen icons and launch app:** `socblock://open/<id>` opens an app directly, so a Shortcuts icon can open it. **Open at launch** opens one app when SocBlock starts.
- **Restricted zones:** each service has zones that can be switched on or off. Users can add their own rules for any service. Zones apply everywhere in SocBlock, so a Shorts link opened from Instagram is blocked too.
- **Strict block screen:** there's no way through. The screen shows the zone name, the service's own message (or the default message) and today's attempt count for that zone. Its only button is **Go back**.
- **Per-app messages:** each service has its own message, with a preview. A default message covers services that don't have one.
- **Friction for loosening:** turning a zone off, or removing a custom rule, needs a confirmation.
- **Entry-point hiding:** optional CSS hides the tabs, shelves and links that lead into enabled zones on that zone's own site.
- **Statistics:**
  - Foreground time, opens and blocked attempts per service and per zone.
  - Today, 7-day and 30-day periods.
  - A daily stacked time chart (tap a day for details), a daily attempts chart, a per-app table and a "Most blocked" list.
- **Messaging and SMS:**
  - Web messaging works unchanged.
  - `sms:` links open the in-app SMS/iMessage composer (`MFMessageComposeViewController`). If the device can't send messages, they go to the Messages app instead.
  - `tel:`, `facetime:` and `mailto:` links are handed to iOS.
  - **New message** on the Apps tab and in Settings writes an SMS or iMessage without leaving SocBlock.
- **Onboarding:** a welcome screen, choosing apps, and guidance on hiding the originals.
- **Design:** system typography and materials, grouped backgrounds, monochrome controls, SF Symbols instead of brand logos, and full light and dark mode support. Color appears only where it carries meaning, in the charts. Inside an app, the strip takes the page's own `theme-color`.

## App-like screen

Until 1.0, an app opened in a browser-style screen with Close, the host name, Back, Forward and Reload. From 2.0 it opens like a native app:

- **No browser chrome.** The web view fills the screen under a 34-point strip in the page's `theme-color` (`WKWebView.themeColor`). The strip's text is black or white depending on the color's luminance. The strip has **‹ Apps**, a status line (name, today's time, items hidden) and **⋯** for the app menu. Double-tapping the status line goes to the start page.
- **Native gestures.** Swipe from the edge for back and forward (`allowsBackForwardNavigationGestures`). Pull down to reload (`UIRefreshControl`). Long-press link previews are off, as in native apps.
- **Apps stay open.** `BrowserPool` keeps the three most recently used apps loaded (least recently used first out, and all background apps are released on a memory warning). Closing or switching away pauses and suspends their media (`pauseAllMediaPlayback`, `setAllMediaPlaybackSuspended`), and reopening returns to the same page. Statistics sessions follow the app on screen.
- **App menu** (sheet): start page, reload, copy link, this app's feed filters with a hidden-items summary, **Switch to** another visible app, and **Back to SocBlock**.
- **Opening paths:** the Apps tab, `socblock://open/<id>` (`CFBundleURLTypes`), and **Open at launch**. Only apps shown on the Apps tab open this way.

## Bilibili app mode

Goal: `m.bilibili.com` should believe it runs inside the official Bilibili iOS app, not in a web browser. The method was worked out by reading Bilibili's mobile-site JavaScript bundles statically (saved to disk and never executed), then confirmed with a headless Chromium probe of the live site using the app's user agent.

What the pages check, and what SocBlock does about it:

1. **User agent.** The pages test `navigator.userAgent` against `/BiliApp|BiliComic/i` and then read `mobi_app/`, `build/`, `os/` and the version tokens. With App mode on, `applicationNameForUserAgent` is the catalog's `appIdentity.userAgent`, filled in on the device:

   `Mobile/15E148 BiliApp/80400100 os/ios model/<iPhone|iPad> mobi_app/<iphone|ipad> build/80400100 osVer/<x.y> network/2 channel/AppStore c_locale/<locale> s_locale/<locale> disable_rcmd/0`

   WebKit puts its own `Mozilla/5.0 (iPhone; CPU iPhone OS …) AppleWebKit/… (KHTML, like Gecko)` in front, which is exactly what the app's web views send. There is no `Version/` or `Safari/` token. The content mode is forced to mobile. The locale token has the app's form: `zh-Hans-CN` becomes `zh-Hans_CN`.
2. **JavaScript bridge.** Inside the app, the pages talk to native code through a bridge object they look for as `window.biliInject` (or a WebKit message handler of that name). The bridge receives `postMessage({method, data: "<JSON with callbackId>"})`, and the app replies through `BiliJsBridge.biliInject.biliCallbackReceived(callbackId, result)`. Once the user agent says BiliApp, the pages' request helpers wait for `global.getContainerInfo`, so a user agent without a bridge would leave them hanging. `SocBlock/Resources/bilibili-bridge.js` is injected at document start, only on Bilibili's hosts (`bilibili.com`, `b23.tv`), and answers:

   | Method | Answer |
   |---|---|
   | `global.getAllSupport` | the methods below; no `net.request*`, so the pages keep making normal web requests |
   | `global.getContainerInfo` | app name, `mobiApp`, platform `ios`, build, OS version, `buvid` / `local_id` from the `buvid3` cookie, fingerprint from `buvid_fp`, device and model names, network, channel |
   | `net.getCsrf` | `{csrf: <bili_jct cookie>}` |
   | `auth.getUserInfo` | `{state: 1, mid, face, userName}` from `api.bilibili.com/x/web-interface/nav` with the site's cookies, or `{state: 0}` |
   | `auth.login` | opens `passport.bilibili.com/h5-app/passport/login?gourl=<callbackUrl>` |

   Other calls get no reply, as from an app version without that feature. The bridge never hands out `SESSDATA`.
3. **App links.** "Open in app" buttons use `bilibili://` links. `AppLinkRewriter` turns 15 kinds into their web pages, so the content opens inside SocBlock: videos (BV and av), spaces, opus and dynamic posts, articles, episodes and seasons, live rooms, tags, search, rankings, `browser?url=` and the home page. Only `http`/`https` results are used. The Bilibili rankings page is a blocked zone, so `bilibili://rank` ends on the block screen.
4. **Leftover prompts.** The `bilibili.prompts` feed filter hides "App内打开" / "打开App…" buttons that remain.

App mode is on by default and can be switched off per app (**App settings › Bilibili › App mode**). When it's off, Bilibili gets Safari's tokens, no bridge and no link rewriting, like every other service. The identity is defined in `catalog.json` (`appIdentity`), so other services could get one the same way. `tests/bilibili-app.test.mjs` and `SocBlockTests/AppModeTests.swift` test all of this (see "Validation results").

## Feed filters

A feed filter (`FeedFilter` in `catalog.json`) hides content without a block screen, because nothing is "entered". It has:

- **selectors:** CSS selectors hidden outright, injected with the entry-point CSS, scoped to the service's hosts.
- **itemSelector** and **textPatterns:** feed items (posts) whose first 16 lines of visible text match one of the expressions, such as a line that is exactly `Sponsored` or `Suggested for you`. Each line is tested on its own, so a post that says "Follow up on yesterday" isn't mistaken for a Follow button.
- **kind:** `ads`, `suggested`, `reels` or `prompts`, for counting.

`blocker.js` scans after the DOM changes (a `MutationObserver`, throttled to 300 ms), on `DOMContentLoaded`, and every 2.5 seconds. It checks an item again only when its text length changes, so items that fill in late are still caught. Hidden elements get `data-socblock-hidden="<kind>"` and an inline `display: none !important`. Each page reports its counts per kind (`{kind: "filtered", document, counts}`), and the app adds the differences per page into the strip's "N hidden".

| Service | Filters (all on by default) |
|---|---|
| YouTube | Ads (promoted and display-ad renderers), App prompts (mealbar promo, App Store links) |
| Instagram | Sponsored posts, Suggested posts ("Suggested for you", "Because you follow", lone "Follow" lines), Reels in the feed (posts linking to `/reel/`), App prompts |
| Threads, Facebook | App prompts |
| X | Promoted posts (a line that is exactly "Ad" or "Promoted"), App prompts |
| Reddit | Promoted posts (`shreddit-ad-post`, comment-page ads), App prompts (xpromo banners, `onelink.me`) |
| Bilibili | Open-app prompts (`.open-app-img`, "App内打开", "打开App…" and similar) |

## Sleep Mode

`SleepSchedule` stores the bedtime and wake time (minutes after midnight), the wind-down and morning buffers, the nights (calendar weekdays), and the apps that stay open.

- A night belongs to the evening it starts on. With 23:00 to 07:00 and 30-minute buffers, Monday's night locks from Monday 22:30 to Tuesday 07:30.
- A bedtime before noon (for example 01:00) is taken as after midnight, so Monday's night then starts on Tuesday at 01:00.
- When a locked app is opened, `BrowserPool` refuses it, records an attempt in the "Sleep Mode" zone, and shows when it opens again. An app already on screen when the lock starts is covered by the same screen within 30 seconds, and its media is paused.
- While a lock is in force, the schedule can't be edited, and turning Sleep Mode off asks for confirmation.

## How blocking works

There are four independent layers, so a zone stays closed however the page tries to reach it:

1. **Navigation policy** (`BrowserModel.webView(_:decidePolicyFor:decisionHandler:)`): every main-frame load is checked against the rule engine. A load into a zone is cancelled before it starts.
2. **URL observation:** key-value observation of `WKWebView.url` catches single-page-app route changes (History API), which don't create navigations. When the page is already inside a zone, SocBlock goes back to the previous page outside it. If there's none, it loads the last safe URL or the start page.
3. **In-page guard** (`SocBlock/Resources/blocker.js`): injected at document start into every main frame. It:
   - stops taps on links into a zone, in the capture phase on `window` so the page never sees them;
   - wraps `history.pushState` / `replaceState` and listens for `popstate` to report route changes;
   - stops `window.open` into a zone;
   - injects the entry-point CSS, scoped to the zone's own hosts, one rule per selector so one unsupported selector can't void the others.
4. **New-window requests** (`createWebViewWith`): links that ask for a new window are checked, then opened in the same view.

Several layers can report the same attempt. Attempts are de-duplicated per zone within 1.5 seconds, and leaving a zone is guarded for 2 seconds against double back-navigation.

Other behaviour:

- **App links:** main-frame loads use WebKit's private `_WKNavigationActionPolicyAllowWithoutTryingAppLink` value (`.allow + 2`), so links stay in SocBlock instead of opening a native app. Custom schemes such as `instagram://`, `youtube://` and `itms-apps://` are dropped, except app links that a service's app identity can rewrite to a web page (see "Bilibili app mode").
- **User agent:** `applicationNameForUserAgent` adds Safari's `Version/x.y Mobile/15E148 Safari/604.1` tokens, so sites don't treat SocBlock as an embedded browser and refuse sign-in. A service with App mode on sends its native app's tokens instead.
- **Storage:** sign-ins use the default persistent `WKWebsiteDataStore`, shared by all services. This is what lets Threads use an Instagram sign-in.

### Rule format

A zone has:

- **hosts:** registrable domains. Subdomains match, so `youtube.com` covers `m.youtube.com`.
- **pathPatterns:** regular expressions matched case-insensitively against the URL path. The same expressions run in Swift (`NSRegularExpression`) and in JavaScript (`RegExp`), so they stick to the syntax both support.
- **hideSelectors:** CSS selectors for entry points.

Custom rules typed by the user are converted by `PathPattern`:

| Input | Regular expression | Blocks |
|---|---|---|
| `/live` | `^/live(/\|$)` | `/live`, `/live/123`; not `/lively` |
| `/live*` | `^/live` | every path starting with `/live` |
| `/*/reels` | `^/[^/]*/reels(/\|$)` | `/anyone/reels` |
| `/` | `^/$` | only the start page |
| `https://site/path` | `^/path(/\|$)` | the path of a pasted address |
| `regex:^/(a\|b)` | `^/(a\|b)` | as written (validated) |

Custom rules also hide links that start with the literal part of the path (`a[href^="/live"]`).

### Built-in catalog

Built-in services live in `SocBlock/Resources/catalog.json`, which both the app and the tests read. The defaults block short-form video. Discovery zones that also act as the search entry point ship switched off.

| Service | Start page | Zone | Default | Paths |
|---|---|---|---|---|
| YouTube | `m.youtube.com` | Shorts | On | `/shorts…`, `/@channel/shorts`, `/channel/…/shorts`, `/c/…/shorts`, `/user/…/shorts` |
| Instagram | `www.instagram.com` | Reels | On | `/reels…`, `/reel/…`, `/<user>/reels`, `/<user>/reel/…` |
| Instagram | | Explore | Off | `/explore/` only (search at `/explore/search/` stays open) |
| Threads | `www.threads.com` | Search & trends | Off | `/search…` (`threads.com` and `threads.net`) |
| Facebook | `m.facebook.com` | Reels | On | `/reel…`, `/reels…` |
| Facebook | | Video | On | `/watch…` |
| X | `x.com/home` | Explore & trends | Off | `/explore…`, `/i/trends` |
| Reddit | `www.reddit.com` | Popular & All | Off | `/r/popular…`, `/r/all…` (not `/r/allergies`) |
| Bilibili | `m.bilibili.com` | Rankings | On | `/ranking…`, `/v/popular…` (`bilibili.com` and `b23.tv`) |

YouTube, Instagram, Threads and Bilibili appear on the Apps tab by default. Facebook, X and Reddit can be switched on in Settings.

When stored settings are loaded, `ServiceCatalog.merge` keeps the user's choices but takes the built-in definitions from the catalog. The choices kept are visibility, zone on/off, feed filter on/off, App mode, messages, custom rules, custom services and ordering. So an app update can fix patterns, selectors and app identities without resetting anything. Settings saved by 1.x, which have no feed filters, app identities, Sleep Mode or launch app, decode with defaults, and Bilibili is added at the end of the list.

## Statistics method

- Time is counted only while a service is open in the foreground. `StatsStore` starts a segment on open, closes it on close or when the app leaves the active state, and flushes every 15 seconds.
- A single segment is capped at 5 minutes, to absorb a missed pause.
- Time is credited to the calendar day on which a segment is flushed.
- An open is counted each time a service is opened from the Apps tab.
- An attempt is counted once per blocked try, per zone, using the 1.5-second de-duplication above.
- Data is kept for 120 days.
- Chart colors follow each service's position in the app list, never its rank. The eight-color order is a validated colorblind-safe categorical palette with separate light and dark steps. A ninth service onwards folds into "Other". Attempts use a single neutral series in a separate chart (no dual axis). The per-app table doubles as the chart's table view.

## Privacy

Nothing leaves the device except the websites' own traffic. Settings, including Sleep Mode, are stored in `Application Support/settings.json` and statistics in `Application Support/stats.json`. Website sign-ins are kept in WebKit's default data store. Deleting the app removes all three.

## File inventory

| Path | Purpose |
|---|---|
| `project.yml` | XcodeGen spec: app target (iOS 16+, iPhone and iPad), unit-test target, scheme |
| `SocBlock/Info.plist` | Bundle metadata, the `socblock` URL scheme, usage descriptions for camera, microphone and photos (needed by websites) |
| `SocBlock/App/SocBlockApp.swift` | App entry, stores and app pool, scene-phase tracking, tab root, onboarding, the app cover, Sleep Mode refusals, launch app, `socblock://open/<id>` |
| `SocBlock/Models/Service.swift` | `Service`, `RestrictedZone`, `FeedFilter`, `AppIdentity`, `SchemeRewrite`, `ServiceCatalog` (load, merge, custom services and rules), `PathPattern` |
| `SocBlock/Models/SettingsStore.swift` | Persisted user settings (with backward-compatible decoding), per-service messages, filter and visibility changes |
| `SocBlock/Models/SleepSchedule.swift` | Sleep Mode schedule and lock windows |
| `SocBlock/Models/StatsStore.swift` | Time, opens and attempts per day; session timing |
| `SocBlock/Blocking/RuleEngine.swift` | URL matching, feed-filter configuration and the injected script source |
| `SocBlock/Blocking/AppLinks.swift` | App-identity user agent and locale token; `AppLinkRewriter` for app links |
| `SocBlock/Browser/BrowserModel.swift` | Web view owner, identity and user scripts, navigation and UI delegates, enforcement layers, hidden-item counts |
| `SocBlock/Browser/BrowserPool.swift` | Keeps recent apps loaded, opens and closes them, Sleep Mode refusals, statistics sessions |
| `SocBlock/Browser/BrowserScreen.swift` | Full-screen app view, the strip and the app menu |
| `SocBlock/Browser/SleepLockView.swift` | The Sleep Mode screen |
| `SocBlock/Browser/BlockedView.swift` | The block screen |
| `SocBlock/Browser/SystemActions.swift` | SMS composer, hand-off of `tel:` / `sms:` / `mailto:` / FaceTime, `sms:` parsing |
| `SocBlock/Views/HomeView.swift` | Apps tab, Sleep Mode banner, hide by touch and hold |
| `SocBlock/Views/StatsView.swift` | Stats tab, charts and tables |
| `SocBlock/Views/SettingsView.swift` | Settings tab (show on Apps tab, routine, per-app settings with App mode, feed filters and Home Screen link), add website |
| `SocBlock/Views/SleepModeView.swift` | Sleep Mode settings |
| `SocBlock/Views/HideAppsGuideView.swift` | Guide to hiding the original apps |
| `SocBlock/Views/OnboardingView.swift` | First-launch flow |
| `SocBlock/Views/Theme.swift` | Design tokens, chart palette, shared components, formatting |
| `SocBlock/Resources/catalog.json` | Built-in services, zones, feed filters and app identities (shared with tests) |
| `SocBlock/Resources/blocker.js` | In-page guard and feed filters |
| `SocBlock/Resources/bilibili-bridge.js` | Bilibili's in-app JavaScript bridge |
| `SocBlock/Resources/Assets.xcassets` | App icon (single 1024 px image) |
| `SocBlockTests/RuleEngineTests.swift` | XCTest: rule engine, path rules, catalog merge, `sms:` parsing, statistics |
| `SocBlockTests/AppModeTests.swift` | XCTest: Bilibili app mode in a real web view, app links, user-agent template |
| `SocBlockTests/SleepAndSettingsTests.swift` | XCTest: Sleep Mode windows, 1.x settings migration, filter and App mode merge, feed-filter config, hiding apps |
| `tests/blocker.test.mjs` | Node tests for `blocker.js`, feed filters and the catalog |
| `tests/bilibili-app.test.mjs` | Node tests: Bilibili sees its app (user agent, bridge protocol, app links) |
| `.github/workflows/build-ipa.yml` | CI: tests, unsigned IPA, releases |

## Build and release

`.github/workflows/build-ipa.yml` runs on every push, pull request and manual dispatch:

1. **In-page script tests** (Ubuntu, Node 22): `node --test tests/*.test.mjs`.
2. **Unit tests** (`macos-26`, default Xcode): XcodeGen generates the project, and the XCTest suite runs on the newest available iPhone simulator.
3. **Unsigned IPA** (`macos-26`):
   - Runs `xcodebuild build -sdk iphoneos CODE_SIGNING_ALLOWED=NO`.
   - Fails if the log contains "nearly matches", which means a WebKit delegate method drifted from the SDK signature and would never be called.
   - Checks that `blocker.js`, `bilibili-bridge.js`, `catalog.json` and `Assets.car` are bundled.
   - Packages `Payload/SocBlock.app` as `SocBlock-<version>.ipa` and uploads it as the `SocBlock-ipa` artifact, kept for 30 days.
4. **Release:** only for tags `v*`, after all jobs pass. Creates a GitHub release with the IPA attached. Tags containing `-` (for example `v0.2.0-beta.1`) become pre-releases. The marketing version comes from the tag, and the build number from the run number.

To publish a release:

```sh
git tag v0.1.0
git push origin v0.1.0
```

The IPA is unsigned on purpose: sideloading tools re-sign it with the installer's Apple ID. To ship a signed build instead, add a signing step with your certificate and provisioning profile stored as repository secrets. Then use `xcodebuild archive` and `-exportArchive`.

## Development

You need a Mac with Xcode 16 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
brew install xcodegen
xcodegen generate
open SocBlock.xcodeproj
```

The `.xcodeproj` is generated and ignored by Git; edit `project.yml` instead.

- Run the in-page script tests on any machine with Node 18 or later: `node --test tests/*.test.mjs`.
- Run the unit tests in Xcode (⌘U) or with `xcodebuild test -scheme SocBlock -destination 'platform=iOS Simulator,name=<iPhone>'`.
- Web views are inspectable (iOS 16.4+): Safari › Develop › your device › the page.

Maintaining the catalog:

- Sites change their markup over time. URL patterns are the enforcement and rarely change; `hideSelectors` are cosmetic and may need updates.
- Edit `catalog.json`, add matching cases to `tests/blocker.test.mjs` and `RuleEngineTests`, and run both suites.
- A service's start page must never match one of its own zones; a test enforces this.
- Feed filters are cosmetic like `hideSelectors`. Prefer exact-line text patterns (`^Sponsored$`) over substrings, and add a "must not hide" case to the tests for each.
- Bilibili app mode: if a future app version changes the user-agent format or the bridge protocol, update `appIdentity.userAgent` in the catalog or `bilibili-bridge.js`, and the matching tests in `tests/bilibili-app.test.mjs`. Bump the `BiliApp/` and `build/` numbers together.

## Assumptions and limitations

- SocBlock only guards what is opened inside it. Hiding or deleting the original apps (and optionally a Screen Time limit with a passcode someone else holds) is part of the setup.
- It's a self-control tool, not parental control. The user can change settings; loosening a rule only asks for confirmation.
- The web versions of the services lack some native-app features, and the sites may nudge you towards the app. Feed filters hide the common prompts.
- Bilibili app mode was checked against the site's code and with tests that use the same protocol, not on a phone with a signed-in account. The live home page looked the same with the app's user agent in a desktop Chromium probe, so the visible change depends on the pages that use the bridge. If a page misbehaves, switch App mode off for Bilibili.
- Feed filters depend on each site's current markup and wording, like entry-point hiding. Text patterns cover English plus common German, French, Spanish, Portuguese, Italian, Japanese and Chinese labels.
- Sleep Mode is a self-control lock: it can be switched off with a confirmation, and the device clock decides when it applies.
- Without the native apps there is no redirect from them into SocBlock (that would need Screen Time). The `socblock://open/<id>` Home Screen icons give the same one-tap way in.
- Short videos embedded in a feed (for example a reel shown inside the Instagram home feed) can still play inline. Opening one as a reel is blocked, as is the Reels tab.
- Threads has no stable URL for its For You feed, so only Search & trends is built in.
- Entry-point hiding depends on each site's current markup and may stop matching after a redesign. Blocking by URL keeps working.
- The app-link suppression uses a private WebKit policy value. That's fine for sideloading, but it may not pass App Store review.
- Free Apple ID sideloading expires after 7 days and allows a limited number of apps.
- Statistics are per device and cover only time spent inside SocBlock.

## Validation results

### 2.0.0, checked on 2026-12-07

- `node --test tests/*.test.mjs`: 27 of 27 tests pass, locally (Node 24) and in CI (Node 22).
  - `tests/blocker.test.mjs` (15) adds the Bilibili zone, feed-filter field checks, hiding ads, suggested posts and feed reels with per-kind counts, items whose text fills in late, host scoping, Bilibili open-app buttons, and X and Reddit promoted posts, each with "must not hide" cases.
  - `tests/bilibili-app.test.mjs` (12) checks that Bilibili sees its app. It covers:
    - the user agent passes the pages' `/BiliApp|BiliComic/i` test, with `mobi_app/iphone` or `ipad`, `build/`, `os/ios` and no Safari token;
    - a js-bridge client written from the pages' protocol finds `window.biliInject` and gets answers for `global.getAllSupport`, `global.getContainerInfo` (`buvid` from cookies, a build that matches the user agent, never `SESSDATA`), `net.getCsrf`, `auth.getUserInfo` (signed in, signed out and offline), `auth.login` and the Android-style message;
    - unknown calls stay unanswered, the bridge stays off other sites and lookalike hosts, and `bilibili://` links map to web pages.
- XCTest on the iOS Simulator (GitHub Actions `macos-26`, Xcode 26.6, build 17F113): 42 passed, 0 failed, 0 skipped. That's the 20 from 1.0 plus 22 new ones:
  - `BilibiliAppModeTests` (6) checks in a real `WKWebView`, with the page loaded at `https://m.bilibili.com/`, that `navigator.userAgent` passes the BiliApp test, `window.biliInject.postMessage` exists, and a `callAsyncJavaScript` round trip gets `global.getAllSupport` and `global.getContainerInfo` answers. It also checks that App mode off, and other services, present Safari with no bridge.
  - `AppLinkTests` (4), `SleepScheduleTests` (6), `SettingsMigrationTests` (3: 1.x settings decode and merge, round trip, filter and App mode merge) and `FeedFilterConfigTests` (3, including hiding X and Reddit and the launch app).
- Unsigned Release build for `iphoneos`:
  - No Swift warnings or errors, and no delegate "nearly matches" warnings.
  - `SocBlock-2.0.0.ipa` is 682 KB and includes `bilibili-bridge.js`.
- Not yet checked: a real device against the live sites, signed in, in particular Bilibili pages that use the bridge, the feed filters on today's markup, and Sleep Mode overnight.

### 1.0.0, checked on 2026-12-03

- `node --test tests/blocker.test.mjs`: 8 of 8 tests pass, locally (Node 24) and in CI (Node 22). They cover 39 URL cases across all built-in zones, catalog field checks, host-scoped CSS, tap interception, History API routes, `window.open` and the double-injection guard.
- XCTest on the iOS Simulator (GitHub Actions `macos-26`, Xcode 26.6): 20 passed, 0 failed, 0 skipped. The tests cover the rule engine, path rules, catalog merge, `sms:` parsing and statistics timing.
- Unsigned Release build for `iphoneos`:
  - No Swift warnings and no delegate "nearly matches" warnings.
  - `SocBlock-0.1.0.ipa` is 515 KB and holds `Payload/SocBlock.app` with `blocker.js`, `catalog.json`, `Assets.car` and the app icons.
  - Info.plist: bundle ID `io.github.azusalina.socblock`, minimum iOS 16.0, iPhone and iPad.
- Not yet checked: behaviour on a real device against the live sites. Sideload the IPA and confirm Reels/Shorts blocking, the block message, DMs, the SMS composer and stats.
- The first CI run found three compile errors that the Linux-side review missed: main-actor default arguments, and an expression too slow to type-check. They were fixed before release.

## History

- **2026-12-07** — 2.0.0. Opening an app no longer means a browser:
  - App-like full-screen screen with the page-colored strip, app menu, swipe-back and pull-to-refresh. Up to three apps stay loaded, so you return to where you left off.
  - Bilibili added, with App mode: the official app's user agent, its JavaScript bridge and `bilibili://` link rewriting, plus tests that Bilibili sees the app.
  - Feed filters for ads, suggested posts, feed reels and open-app prompts, with hidden counts.
  - Sleep Mode, Show on Apps tab toggles (hide Reddit, X and others), hide by touch and hold, Open at launch, and `socblock://open/<id>` links for Home Screen icons.
  - Research reference: SocialLite (see "Reference: SocialLite").
- **2026-12-03** — 1.0.0. First stable release, published as GitHub release `v1.0.0` from `main`. Same features as 0.1.0. The local product folder is now `soc-banned`; the GitHub repository is still `Azusalina/soc-block`.
- **2026-12-03** — 0.1.0. First version:
  - In-app browser with four-layer zone enforcement, strict block screen, per-app messages, statistics, SMS composer and system hand-off, onboarding and the hide-the-originals guide.
  - Built-in catalog for six services, plus custom websites and rules.
  - GitHub Actions pipeline producing an unsigned IPA and releases.
