# SocBlock

## What is it?

SocBlock is an iPhone and iPad app that opens the social apps you choose (YouTube, Instagram, Threads, Facebook, X, Reddit, or any website) inside itself. It keeps the parts that pull you in, such as Reels, Shorts and Explore, closed. When you try to enter one of these zones, SocBlock shows the message you wrote for that app, and the zone stays closed. SocBlock also records time spent, opens and blocked attempts per app. Messages, calls and SMS keep working, both inside the apps and through iOS. For how it works, the built-in rules, limitations and the build pipeline, see [description.md](description.md).

## How to use

**You need**

- An iPhone or iPad with iOS 16 or later.
- A sideloading tool and an Apple ID: [AltStore](https://altstore.io) or SideStore, [Sideloadly](https://sideloadly.io), or TrollStore on supported devices. The IPA is unsigned, and the tool signs it with your Apple ID. With a free Apple ID, the app must be refreshed every 7 days.

**Install**

1. Download `SocBlock-<version>.ipa` from the repository's **Releases** page. Builds that haven't been released yet are under **Actions › Build IPA › SocBlock-ipa**, which is a zip containing the IPA.
2. Open the IPA with your sideloading tool and install it.
3. If iOS asks, turn on **Settings › Privacy & Security › Developer Mode**. Then trust your Apple ID under **Settings › General › VPN & Device Management**.

**First launch**

SocBlock walks you through three steps: what it does, which apps to show, and how to hide the original apps.

**Daily use**

- **Apps tab:** tap an app to open it inside SocBlock. Sign in once and SocBlock remembers you. The bar at the top has Close, Back, Forward and Reload. Double-tap the app name to return to its start page.
- **Blocked zones:** tapping Reels, Shorts or another blocked zone shows your message with today's attempt count. **Go back** is the only way out.
- **Staying in touch:** in-app messaging, such as Instagram Direct, works as usual. Phone, SMS, FaceTime and mail links open iOS. **New message** on the Apps tab writes an SMS or iMessage without leaving SocBlock.
- **Stats tab:** shows time, opens and blocked attempts for today, the last 7 days or the last 30 days, broken down by app and by zone. Tap a day in the chart to see its numbers.

**Hide the original apps**

SocBlock only guards what you open inside it, so put the original apps out of reach:

- iOS 18 or later: touch and hold the app icon, then **Require Face ID › Hide and Require Face ID**.
- Or: touch and hold the app icon, then **Remove App › Remove from Home Screen**, or **Delete App**.

Optionally, add a 1-minute limit under **Settings › Screen Time › App Limits**. For all the options, go to **Settings › Hide the original apps** in SocBlock.

**Configure (Settings tab)**

- **Apps:** show or hide each app, or add any website.
- **An app's page:**
  - Turn its blocked zones on or off. Turning a zone off asks you to confirm.
  - Add your own path rules. `/live` blocks `/live` and everything under it, `/live*` blocks every path that starts with `/live`, `/*/reels` blocks a single path segment, and `regex:` lets you write an expression.
  - Write its **block message**.
- **Default block message:** used by any app that has no message of its own.
- **Hide entry points:** hides tabs and shelves that lead into blocked zones.
- **Reset statistics:** deletes all recorded time, opens and attempts.

**Remove**

Touch and hold SocBlock, then choose **Remove App › Delete App**. This deletes its settings, statistics and website sign-ins. To bring back a hidden app, open the **Hidden** folder at the bottom of the App Library, touch and hold the app, and choose **Don't Require Face ID**.
