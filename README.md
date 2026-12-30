# Quota for Mac

[![Total downloads](https://img.shields.io/github/downloads/michaelguez-hutchymike/QuotaMac/total?color=00a6b5)](https://github.com/michaelguez-hutchymike/QuotaMac/releases)

See how much of your weekly Codex quota is left without leaving your editor. Quota puts the percentage in your Mac’s menu bar. Click it to see when your limit resets or keep the floating panel open while you work.

**[Download Quota 1.4 for Mac](https://github.com/michaelguez-hutchymike/QuotaMac/releases/download/v1.4/Quota-1.4.dmg)** · [Release notes](https://github.com/michaelguez-hutchymike/QuotaMac/releases/tag/v1.4) · [Guide en français](Installation-fr.txt)

<p align="center">
  <img src="docs/quota.png" width="288" alt="Full Quota panel with 74% left, the weekly reset date and a countdown to an estimated reset">
  &nbsp;&nbsp;
  <img src="docs/compact.png" width="288" alt="Compact Quota panel showing the same quota and reset times">
</p>
<p align="center"><em>Full and compact views with sample data.</em></p>

## Get started

Quota runs on **macOS 13 or later** on Apple silicon and Intel Macs. You need a compatible [Codex client](https://developers.openai.com/codex/cli/) signed in to an account with a weekly limit. The client may have its own macOS requirements.

1. Open the DMG, launch Quota and choose **Install**. The app copies itself to your user Applications folder.
2. Allow notifications if you want reset alerts. If prompted, allow Quota to open at login.
3. Click the percentage in the menu bar. Drag the bottom handle to adjust the panel’s height, or click the arrow at the top to switch between full and compact views.

**Upgrading from 1.3 or earlier?** Quit Quota using the power button on the panel, replace the existing app in the same folder and reopen it. The [installation guide](Installation.txt) covers sign-in, troubleshooting and removal.

## App updates

Starting with 1.4, Quota checks its [signed GitHub feed](appcast.xml) once a day while running. Click the **circled down arrow** in either panel size to check now. When a new release is available, choose **Install Update** to let Sparkle download, verify and install it. Silent installation is off by default.

Update checks contact GitHub. Quota does not include Codex credentials or quota readings in these requests. Sparkle verifies the feed signature, the bundle identifier and the download signature before extraction.

## Language and local time

Version 1.4 uses French when your Mac’s primary language is French, including regional variants. All other languages default to English. Restart Quota after changing your language. The panel and notifications use the Mac’s time zone.

## What the two reset times mean

- **Weekly reset** comes from your Codex account. Quota checks the local Codex client every 30 seconds.
- **Estimated reset** comes from [ChatGPT Resets](https://chatgptresets.com/), an independent tracker. The countdown is an estimate. Your account may reset earlier or later. When no reset is scheduled, Quota shows the last reported time if available.

Quota checks the tracker at launch, every two hours while the Mac is awake and when you refresh manually. The first successful check sets a baseline. A new future reset triggers an alert when detected. If system banners are unavailable, Quota shows a temporary in-app banner.

## Privacy and distribution

Quota starts a local Codex app-server process to read rate limits. Codex handles authentication. Quota does not read your conversations or store API keys or passwords. It saves panel preferences and previously seen reset times locally.

The tracker receives a normal web request without your Codex credentials or quota. Changes to the tracker’s HTML or the Codex protocol can temporarily affect the display.

The release DMG is signed with Michael Guez’s Developer ID and notarized by Apple. This independent project is unaffiliated with OpenAI and ChatGPT Resets.

## Build and contribute

On a Mac with Xcode and its command line tools installed, run the following command from the repository root.

```sh
./build.sh
```

The first build downloads [Sparkle 2.11.2](https://github.com/sparkle-project/Sparkle/releases/tag/2.11.2) and verifies the pinned SHA-256 digest. The script generates the icon, builds both architectures, applies an ad hoc signature, runs offline tests in English and French, and verifies `build/Quota.dmg`. Local builds are not notarized. Use `./build.sh --app` to skip packaging.

[Contributions are welcome](CONTRIBUTING.md). Released under the [MIT license](LICENSE). [Sparkle license and credits](Sparkle-LICENSE.txt).
