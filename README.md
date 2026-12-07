# SocBlock

## What is it?

SocBlock is an iPhone and iPad app that runs the social apps you choose (YouTube, Instagram, Threads, Facebook, X, Reddit, Bilibili, or any website) inside itself, full screen and app-like, with no browser bar. It keeps the parts that pull you in, such as Reels, Shorts and Explore, closed: when you try to enter one of these zones, SocBlock shows the message you wrote for that app, and the zone stays closed. Feed filters quietly hide ads, suggested posts and "open the app" prompts. Sleep Mode locks the apps overnight. Bilibili is told it runs inside its own iOS app rather than a web browser. SocBlock also records time spent, opens and blocked attempts per app. Messages, calls and SMS keep working, both inside the apps and through iOS. For how it works, the built-in rules, the research behind it, limitations and the build pipeline, see [description.md](description.md).

## How to use

**You need**

- An iPhone or iPad with iOS 16 or later.
- A sideloading tool and an Apple ID: [AltStore](https://altstore.io) or SideStore, [Sideloadly](https://sideloadly.io), or TrollStore on supported devices. The IPA is unsigned, and the tool signs it with your Apple ID. With a free Apple ID, the app must be refreshed every 7 days.

**Install**

1. Download `SocBlock-<version>.ipa` from the repository's **Releases** page. Builds that haven't been released yet are under **Actions › Build IPA › SocBlock-ipa**, which is a zip containing the IPA.
2. Open the IPA with your sideloading tool and install it. Installing over 1.x keeps your settings, statistics and sign-ins.
3. If iOS asks, turn on **Settings › Privacy & Security › Developer Mode**. Then trust your Apple ID under **Settings › General › VPN & Device Management**.

**First launch**

SocBlock walks you through three steps: what it does, which apps to show, and how to hide the original apps (skip this if you've already deleted them).

**Daily use**

- **Apps tab:** tap an app to open it full screen. Sign in once and SocBlock remembers you. Use the site's own tabs to get around, swipe from the left edge to go back, and pull down to reload.
- **The strip at the top:** **‹ Apps** returns to SocBlock, and the app stays where you left it, as when you switch between real apps. The middle shows today's time and how many items the feed filters hid; double-tap it for the start page. **⋯** opens the app menu: start page, reload, copy link, this app's feed filters, switch to another app, and back to SocBlock.
- **Blocked zones:** tapping Reels, Shorts or another blocked zone shows your message with today's attempt count. **Go back** is the only way out.
- **Sleep Mode:** during your sleep hours, opening an app shows when it opens again. The Apps tab shows when the lock starts.
- **Hide an app:** touch and hold it on the Apps tab and choose **Hide from Apps tab**.
- **Staying in touch:** in-app messaging, such as Instagram Direct, works as usual. Phone, SMS, FaceTime and mail links open iOS. **New message** on the Apps tab writes an SMS or iMessage without leaving SocBlock.
- **Stats tab:** shows time, opens and blocked attempts for today, the last 7 days or the last 30 days, broken down by app and by zone. Tap a day in the chart to see its numbers.

**Hide the original apps**

If the original apps are still installed, put them out of reach, because SocBlock only guards what you open inside it:

- iOS 18 or later: touch and hold the app icon, then **Require Face ID › Hide and Require Face ID**.
- Or: touch and hold the app icon, then **Remove App › Remove from Home Screen**, or **Delete App**.

Optionally, add a 1-minute limit under **Settings › Screen Time › App Limits**. For all the options, go to **Settings › Hide the original apps** in SocBlock.

**Configure (Settings tab)**

- **Show on Apps tab:** switch each app on or off, for example turn off Reddit and X to hide them. Their blocked zones still apply to links opened from other apps.
- **App settings › an app:**
  - **App mode** (Bilibili): on by default, so Bilibili sees its official iOS app instead of a browser. Turn it off to present Safari instead.
  - Turn its blocked zones on or off. Turning a zone off asks you to confirm.
  - **Feed filters:** choose what's hidden, such as ads, suggested posts, reels in the feed, and "open the app" prompts.
  - Add your own path rules. `/live` blocks `/live` and everything under it, `/live*` blocks every path that starts with `/live`, `/*/reels` blocks a single path segment, and `regex:` lets you write an expression.
  - Write its **block message**.
  - **Home Screen icon:** copy the `socblock://open/<app>` link, then in the Shortcuts app make a shortcut with **Open URL** and that link and choose **Add to Home Screen**. The icon opens that app straight inside SocBlock.
  - **Add a website** adds any site as an app.
- **Sleep Mode:** bedtime, wake-up, wind-down and morning buffers, which nights, and apps that stay open. While Sleep Mode is on, the schedule is locked, and turning it off asks you to confirm.
- **Open at launch:** open one app straight away when SocBlock starts.
- **Default block message:** used by any app that has no message of its own.
- **Hide entry points:** hides tabs and shelves that lead into blocked zones.
- **Reset statistics:** deletes all recorded time, opens and attempts.

**Remove**

Touch and hold SocBlock, then choose **Remove App › Delete App**. This deletes its settings, statistics and website sign-ins. To bring back a hidden app, open the **Hidden** folder at the bottom of the App Library, touch and hold the app, and choose **Don't Require Face ID**.
