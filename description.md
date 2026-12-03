# SocBlock — description

Detailed documentation for SocBlock. The [README](README.md) covers what it is and how to use it.

## Purpose and approach

iOS sandboxing means no app can change what happens inside another app. SocBlock can't remove Reels from the native Instagram app. Instead, it opens each chosen service's website in its own browser (WebKit) and enforces the rules there. The original apps are then hidden or removed, so SocBlock becomes the only way in. The app explains how in onboarding and in **Settings › Hide the original apps**.

This approach was chosen over Apple's Screen Time API (FamilyControls / ManagedSettings) for three reasons:

- Screen Time can lock a whole app, but not a feature inside it.
- It needs a paid developer account and Apple's approval of the Family Controls entitlement.
- It can't be used from an unsigned, sideloaded IPA.

## Features

- **Nested apps:** YouTube, Instagram, Threads, Facebook, X and Reddit are built in, and any website can be added. Each one opens full screen with a slim native bar: Close, the current host, Back, Forward and Reload. Double-tapping the title returns to the start page.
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
- **Design:** system typography and materials, grouped backgrounds, monochrome controls, SF Symbols instead of brand logos, and full light and dark mode support. Color appears only where it carries meaning, in the charts.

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

- **App links:** main-frame loads use WebKit's private `_WKNavigationActionPolicyAllowWithoutTryingAppLink` value (`.allow + 2`), so links stay in SocBlock instead of opening a native app. Custom schemes such as `instagram://`, `youtube://` and `itms-apps://` are dropped.
- **User agent:** `applicationNameForUserAgent` adds Safari's `Version/x.y Mobile/15E148 Safari/604.1` tokens, so sites don't treat SocBlock as an embedded browser and refuse sign-in.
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

YouTube, Instagram and Threads appear on the Apps tab by default. Facebook, X and Reddit can be switched on in Settings.

When stored settings are loaded, `ServiceCatalog.merge` keeps the user's choices but takes the built-in definitions from the catalog. The choices kept are visibility, zone on/off, messages, custom rules, custom services and ordering. So an app update can fix patterns and selectors without resetting anything.

## Statistics method

- Time is counted only while a service is open in the foreground. `StatsStore` starts a segment on open, closes it on close or when the app leaves the active state, and flushes every 15 seconds.
- A single segment is capped at 5 minutes, to absorb a missed pause.
- Time is credited to the calendar day on which a segment is flushed.
- An open is counted each time a service is opened from the Apps tab.
- An attempt is counted once per blocked try, per zone, using the 1.5-second de-duplication above.
- Data is kept for 120 days.
- Chart colors follow each service's position in the app list, never its rank. The eight-color order is a validated colorblind-safe categorical palette with separate light and dark steps. A ninth service onwards folds into "Other". Attempts use a single neutral series in a separate chart (no dual axis). The per-app table doubles as the chart's table view.

## Privacy

Nothing leaves the device except the websites' own traffic. Settings are stored in `Application Support/settings.json` and statistics in `Application Support/stats.json`. Website sign-ins are kept in WebKit's default data store. Deleting the app removes all three.

## File inventory

| Path | Purpose |
|---|---|
| `project.yml` | XcodeGen spec: app target (iOS 16+, iPhone and iPad), unit-test target, scheme |
| `SocBlock/Info.plist` | Bundle metadata, usage descriptions for camera, microphone and photos (needed by websites) |
| `SocBlock/App/SocBlockApp.swift` | App entry, stores, scene-phase tracking, tab root, onboarding presentation |
| `SocBlock/Models/Service.swift` | `Service`, `RestrictedZone`, `ServiceCatalog` (load, merge, custom services and rules), `PathPattern` |
| `SocBlock/Models/SettingsStore.swift` | Persisted user settings and per-service messages |
| `SocBlock/Models/StatsStore.swift` | Time, opens and attempts per day; session timing |
| `SocBlock/Blocking/RuleEngine.swift` | URL matching and the injected script source |
| `SocBlock/Browser/BrowserModel.swift` | Web view owner, navigation and UI delegates, enforcement layers |
| `SocBlock/Browser/BrowserScreen.swift` | Full-screen browser view and native bar |
| `SocBlock/Browser/BlockedView.swift` | The block screen |
| `SocBlock/Browser/SystemActions.swift` | SMS composer, hand-off of `tel:` / `sms:` / `mailto:` / FaceTime, `sms:` parsing |
| `SocBlock/Views/HomeView.swift` | Apps tab |
| `SocBlock/Views/StatsView.swift` | Stats tab, charts and tables |
| `SocBlock/Views/SettingsView.swift` | Settings tab, per-service settings, add website |
| `SocBlock/Views/HideAppsGuideView.swift` | Guide to hiding the original apps |
| `SocBlock/Views/OnboardingView.swift` | First-launch flow |
| `SocBlock/Views/Theme.swift` | Design tokens, chart palette, shared components, formatting |
| `SocBlock/Resources/catalog.json` | Built-in services and zones (shared with tests) |
| `SocBlock/Resources/blocker.js` | In-page guard |
| `SocBlock/Resources/Assets.xcassets` | App icon (single 1024 px image) |
| `SocBlockTests/RuleEngineTests.swift` | XCTest: rule engine, path rules, catalog merge, `sms:` parsing, statistics |
| `tests/blocker.test.mjs` | Node tests for `blocker.js` and the catalog |
| `.github/workflows/build-ipa.yml` | CI: tests, unsigned IPA, releases |

## Build and release

`.github/workflows/build-ipa.yml` runs on every push, pull request and manual dispatch:

1. **In-page guard tests** (Ubuntu, Node 22): `node --test tests/blocker.test.mjs`.
2. **Unit tests** (`macos-26`, default Xcode): XcodeGen generates the project, and the XCTest suite runs on the newest available iPhone simulator.
3. **Unsigned IPA** (`macos-26`):
   - Runs `xcodebuild build -sdk iphoneos CODE_SIGNING_ALLOWED=NO`.
   - Fails if the log contains "nearly matches", which means a WebKit delegate method drifted from the SDK signature and would never be called.
   - Checks that `blocker.js`, `catalog.json` and `Assets.car` are bundled.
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

- Run the guard tests on any machine with Node 18 or later: `node --test tests/blocker.test.mjs`.
- Run the unit tests in Xcode (⌘U) or with `xcodebuild test -scheme SocBlock -destination 'platform=iOS Simulator,name=<iPhone>'`.
- Web views are inspectable (iOS 16.4+): Safari › Develop › your device › the page.

Maintaining the catalog:

- Sites change their markup over time. URL patterns are the enforcement and rarely change; `hideSelectors` are cosmetic and may need updates.
- Edit `catalog.json`, add matching cases to `tests/blocker.test.mjs` and `RuleEngineTests`, and run both suites.
- A service's start page must never match one of its own zones; a test enforces this.

## Assumptions and limitations

- SocBlock only guards what is opened inside it. Hiding or deleting the original apps (and optionally a Screen Time limit with a passcode someone else holds) is part of the setup.
- It's a self-control tool, not parental control. The user can change settings; loosening a rule only asks for confirmation.
- The web versions of the services lack some native-app features, and the sites may nudge you towards the app.
- Short videos embedded in a feed (for example a reel shown inside the Instagram home feed) can still play inline. Opening one as a reel is blocked, as is the Reels tab.
- Threads has no stable URL for its For You feed, so only Search & trends is built in.
- Entry-point hiding depends on each site's current markup and may stop matching after a redesign. Blocking by URL keeps working.
- The app-link suppression uses a private WebKit policy value. That's fine for sideloading, but it may not pass App Store review.
- Free Apple ID sideloading expires after 7 days and allows a limited number of apps.
- Statistics are per device and cover only time spent inside SocBlock.

## Validation results

Checked on 2026-12-03:

- `node --test tests/blocker.test.mjs`: 8 of 8 tests pass, locally (Node 24) and in CI (Node 22). They cover 39 URL cases across all built-in zones, catalog field checks, host-scoped CSS, tap interception, History API routes, `window.open` and the double-injection guard.
- XCTest on the iOS Simulator (GitHub Actions `macos-26`, Xcode 26.6): 20 passed, 0 failed, 0 skipped. The tests cover the rule engine, path rules, catalog merge, `sms:` parsing and statistics timing.
- Unsigned Release build for `iphoneos`:
  - No Swift warnings and no delegate "nearly matches" warnings.
  - `SocBlock-0.1.0.ipa` is 515 KB and holds `Payload/SocBlock.app` with `blocker.js`, `catalog.json`, `Assets.car` and the app icons.
  - Info.plist: bundle ID `io.github.azusalina.socblock`, minimum iOS 16.0, iPhone and iPad.
- Not yet checked: behaviour on a real device against the live sites. Sideload the IPA and confirm Reels/Shorts blocking, the block message, DMs, the SMS composer and stats.
- The first CI run found three compile errors that the Linux-side review missed: main-actor default arguments, and an expression too slow to type-check. They were fixed before release.

## History

- **2026-12-03** — 1.0.0. First stable release, published as GitHub release `v1.0.0` from `main`. Same features as 0.1.0. The local product folder is now `soc-banned`; the GitHub repository is still `Azusalina/soc-block`.
- **2026-12-03** — 0.1.0. First version:
  - In-app browser with four-layer zone enforcement, strict block screen, per-app messages, statistics, SMS composer and system hand-off, onboarding and the hide-the-originals guide.
  - Built-in catalog for six services, plus custom websites and rules.
  - GitHub Actions pipeline producing an unsigned IPA and releases.
