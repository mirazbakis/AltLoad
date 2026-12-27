<div align="center">

<img src="docs/assets/logo.svg" width="120" height="120" alt="AltLoad">

# AltLoad

**Install AltStore, SideStore and LiveContainer from your iPhone, signed with your own Apple ID. No computer, no shared certificate.**

**Works on iOS 17.4 and later, including iOS 27.** No computer needed on iOS 27. Older versions need one pairing file, made once on a computer.

[![Latest release](https://img.shields.io/github/v/release/mirazbakis/AltLoad?label=release&style=for-the-badge)](https://github.com/mirazbakis/AltLoad/releases/latest)
[![Downloads](https://img.shields.io/github/downloads/mirazbakis/AltLoad/total?style=for-the-badge)](https://github.com/mirazbakis/AltLoad/releases)
[![iOS](https://img.shields.io/badge/iOS-17.4%2B-blue?style=for-the-badge)](#requirements)
[![Stars](https://img.shields.io/github/stars/mirazbakis/AltLoad?style=for-the-badge)](https://github.com/mirazbakis/AltLoad/stargazers)
[![Discord](https://img.shields.io/badge/JOIN-5865F2?logo=discord&logoColor=white&style=for-the-badge)](https://discord.gg/KZQFCpcrss)

[Install](https://altload.org/) · [Download the IPA](https://github.com/mirazbakis/AltLoad/releases/latest/download/AltLoad.ipa) · [Add the source](https://altdirect.app/?url=https://raw.githubusercontent.com/mirazbakis/AltLoad/main/source.json) · [Releases](https://github.com/mirazbakis/AltLoad/releases) · [Discord](https://discord.gg/KZQFCpcrss)

English · [简体中文](README.zh-Hans.md) · [Русский](README.ru.md) · [Français](README.fr.md) · [한국어](README.ko.md) · [Türkçe](README.tr.md)

</div>

> [!CAUTION]
> **altload.org** and this repository are the only official sources. AltLoad is free and handles your Apple ID password and pairing data, so a copy from anywhere else could be modified to steal them. Already used one? Delete it and change your Apple ID password at [account.apple.com](https://account.apple.com).

## Why AltLoad

**Your iPhone does everything.** Pair, sign, install, refresh and turn on JIT in one app, with your own certificate.

- **Your certificate, nobody else's.** Apps are signed with your own Apple ID, free or paid, so nobody can revoke them for everyone at once
- **Refreshes in seconds.** AltLoad renews an app's profile in place instead of downloading and reinstalling it, and it can refresh itself too
- **Any app, not just stores.** Install IPAs from Files, links and sources, and change their name, icon, tweaks and more first
- **See what you install.** AltLoad compares an app with what its source says, shows what it may use, and lets you look inside
- **JIT built in.** One tap, Siri or the Home Screen, with scripts
- **Your data stays yours.** Back up an app's data, or take an app off the iPhone and bring it back where you left it
- **A whole developer portal.** Certificates, App IDs, devices, app groups and profiles, managed from your iPhone
- **Automate it.** 31 Shortcuts actions, automatic refresh, reminders and widgets
- **Helps when something's wrong.** One button checks your whole setup, and errors come with what they mean and what to do
- **Install it yourself, too.** [altpair](https://github.com/mirazbakis/AltPair) puts AltLoad on your iPhone with one command and your own Apple ID, guided step by step
- **45 languages**, free, with no ads

## What it does

Sideloading usually needs either a computer that signs your apps and refreshes them every 7 days, or a shared certificate that Apple can revoke at any time. AltLoad does the computer's job on the iPhone: it pairs the phone with itself, signs the store with your own Apple ID, installs it, and then acts as AltServer on the same device so AltStore can refresh. It works with a free Apple ID, and your password goes to Apple only.

| | With a computer | With a shared certificate | With AltLoad |
| :-- | :-- | :-- | :-- |
| Needs a computer | Yes, for install and every refresh | Usually only to set up | No on iOS 27. One pairing file on iOS 17.4 to 26 |
| Can be revoked without notice | No | Yes, by Apple or the certificate's owner | No. The certificate is yours |
| Weekly refresh | Computer on the same network | Not tied to your Apple ID | On the iPhone |
| JIT | Needs a computer-side tool | Not part of the certificate | Built in |
| Cost | Free Apple ID works | Set by whoever runs the certificate | Free |

## Requirements

AltLoad needs iOS 27 or later to work without a computer. It also works on iOS 17.4 to 26 with an imported pairing file.

| iOS | Installing and signing | Pairing |
| :-- | :-- | :-- |
| **27 and later** | Supported | On the iPhone, with no computer |
| **26.4 to 26.x** | Supported | Import a remote pairing file made once on a computer with [iloader](https://github.com/nab138/iloader) or [idevice_pair](https://github.com/jkcoxson/idevice_pair) |
| **17.4 to 26.3** | Supported | Import a pairing file made once on a computer with either tool |
| **17.3 and earlier** | Not supported | Not supported |

You also need:

- [Developer Mode](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device) turned on
- [WireGuard](https://apps.apple.com/app/wireguard/id1441195209) from the App Store. AltLoad adds its "AltLoad" tunnel to it for you
- The **AltLoad DNS** configuration profile, needed for every install route
- An Apple ID. With a free one, apps last 7 days

## Install

**1. Get AltLoad.** Pick one route:

| Route | Best for | How |
| :-- | :-- | :-- |
| **Direct Install** | The fastest route. Uses a shared certificate, so it can be revoked | Open [altload.org](https://altload.org/) in Safari, accept the Terms, add the DNS profile and tap a signed install |
| **AltStore or SideStore** | You already run one | [Add the source](https://altdirect.app/?url=https://raw.githubusercontent.com/mirazbakis/AltLoad/main/source.json) and get updates there |
| **Your own signer** | You sign IPAs yourself | Download `AltLoad.ipa` from [Releases](https://github.com/mirazbakis/AltLoad/releases) |

**2. Pair your iPhone.** On iOS 27 and later, open **Tools › Pair** in AltLoad, then go to **Settings › Privacy & Security › Developer Mode › Pair with AltLoad** and enter the code. On iOS 17.4 to 26, tap **Import Pairing File** in **Tools › Pair** and choose the file you made on a computer.

**3. Install a store.** Switch the AltLoad tunnel on in WireGuard (AltLoad adds it from **Settings › VPN** or the Install tab's VPN step), choose a store on the **Install** tab and sign in.

**4. Install more apps (optional).** In the Install tab's **+** menu, open **Sources** to add a source and install its apps, or choose **IPA from Files** for an IPA you have. See [Sources](docs/SOURCES.md).

## Features

### Install
- **Stores:** AltStore Classic and Beta, SideStore and SideStore + LiveContainer, stable or nightly. Also Husk, UTM, MeloNX and Madeira
- **Your own IPAs:** from Files, a link, or another app's share sheet. They get Increased Memory Limit by themselves
- **Sources:** add AltStore, ESign, Scarlet and plain app lists. App pages have screenshots, permissions, release notes and older versions
- **News:** posts from your sources on one page
- **Checks before installing:** size, version, bundle ID and SHA-256 compared with the source, and what the app may ask for
- **Queue:** pick several apps and install them one after another
- **A friend's iPhone:** pair another iPhone on iOS 27 and install a store or your own IPA on it from yours
- **In the Dynamic Island:** how far an install is, and when it needs you. It goes on while you use another app
- **Says early what can't work:** an app that needs a newer iOS or more space stops before it's signed

### Customize
- **Make it yours:** change an IPA's name, icon, bundle ID, version, Info.plist and entitlements, or force Liquid Glass on or off
- **Tweaks:** add `.dylib`, `.deb` and `.zip` tweaks, and take out the parts you don't need
- **Look inside:** an IPA's files, Info.plist, entitlements and libraries
- **Export:** save the changed app, or the signed one, as an IPA
- **Stores too:** SideStore, AltStore and the others keep your changes with every update

### Refresh
- **Renew in place:** a new profile in seconds, with no reinstall
- **AltLoad too:** signed with your own Apple ID, it refreshes and updates itself like any other app
- **Automatic refresh:** renews apps before they expire and signs revoked ones again, with the tunnel on and the password saved
- **Notes:** write a line about an app, shown under its name
- **Refresh All, Update All**, a refresh history, and notifications before an app expires or when it has an update
- **Widgets:** the days your apps have left, on the Home Screen and Lock Screen. For an AltLoad signed with your own Apple ID
- **AltServer on your iPhone:** AltStore finds AltLoad the way it finds a computer

### Your apps and their data
- **App data backups:** save an app's data, restore it, or move it as a `.zip`
- **Deactivate and activate:** free one of a free Apple ID's 3 places and get the app back later with its data
- **Pairing files:** put this iPhone's pairing file in SideStore, StikDebug and other apps

### Signing and your Apple ID
- **Developer Portal:** see and manage certificates, App IDs, devices, app groups and profiles
- **Several Apple IDs and teams:** each app remembers the one that signed it
- **Certificates you already have:** sign with the one from SideStore, AltStore or a computer tool instead of revoking it
- **Export:** a password-protected `.p12` and your `.mobileprovision`
- **Entitlements:** per-app capabilities, with presets for emulators and network tools

### JIT, location and Shortcuts
- **JIT:** from Tools, Shortcuts, Siri, the Home Screen or a link, `stikjit://` included. It follows LiveContainer when that opens itself again. Pin your apps and run scripts
- **Location:** simulate a place, save favourites, plan a route with several stops, pause it, choose how it ends, and play routes from GPX, KML, GeoJSON, CSV and text files. It can stop by itself after a while
- **Shortcuts:** refresh, install, set the location, check the VPN, place pairing files, fix SideStore's sign-in and more
- **Links:** `altload://install?url=…`, `altload://source?url=…`, `altload://refresh`, `altload://portal`, `altload://jit` and more

### Setup and help
- **Pair on the iPhone:** on iOS 27, enter a code from your Dynamic Island. No computer
- **Fix My Connection:** checks the internet, VPN, pairing, Developer Mode, Apple ID and anisette server, and helps fix what's wrong
- **Error help and connection details:** what an error means, and what AltLoad sees on your network
- **Without the VPN (beta):** only for pairing files made on a computer, for example with iloader. AltLoad then connects over Wi-Fi or Personal Hotspot by itself. If you paired in AltLoad itself, you still need the VPN
- **Server Status:** which anisette servers answer right now, and how fast
- **Appearance:** AltLoad's color and sounds
- **Mobile data (beta):** connect with Airplane Mode or two Shortcuts when there's no Wi-Fi
- **Backup and restore:** your settings and sources in a file, with your Apple ID passwords only if you turn that on, locked with a password you choose. A separate, locked account file moves your Apple IDs to another iPhone
- **Logs:** copy a report or open a filled-in GitHub issue. Emails are masked and passwords are never logged

**Languages:** Arabic, Azerbaijani, Bengali, Chinese (Simplified and Traditional), Czech, Danish, Dutch, English, Filipino, Finnish, French, German, Greek, Gujarati, Hebrew, Hindi, Hungarian, Icelandic, Indonesian, Italian, Japanese, Kannada, Kazakh, Korean, Malay, Malayalam, Marathi, Norwegian, Persian, Polish, Portuguese (Brazil), Romanian, Russian, Spanish, Swahili, Swedish, Tamil, Telugu, Thai, Turkish, Ukrainian, Urdu, Uzbek and Vietnamese.

## Troubleshooting

When something fails, open **Settings › Logs** and tap **Copy**, or tap **Copy Log** on the error screen. Paste it into an [issue](https://github.com/mirazbakis/AltLoad/issues). The most common problems are below; [Troubleshooting](docs/TROUBLESHOOTING.md) has the full list.

<details>
<summary><b>"Can't connect to this iPhone" or "Connection refused"</b></summary>
<br>

The AltLoad tunnel must be on in WireGuard, Developer Mode on, and this iPhone paired in **Tools › Pair**. Allow Local Network access if AltLoad asks. Turn off any other VPN or proxy app. If it still fails, turn AltLoad off and on in WireGuard, or pair again.
</details>

<details>
<summary><b>"Couldn't open a tunnel to this device"</b></summary>
<br>

The pairing service answered, but the next connection stalled. Turn AltLoad off and on in WireGuard, wait a few seconds and try again.
</details>

<details>
<summary><b>Sign-in fails</b></summary>
<br>

Leave **Settings › Anisette** on **Automatic**. If sign-in still fails, tap **Reset Anisette Data** and try again a few minutes later. If AltLoad says Apple's sign-in server is busy (503), wait about 10 minutes: AltLoad pauses sign-ins for that long. If it says sign-ins are paused, wait for the time it shows.
</details>

<details>
<summary><b>"Not enough available App IDs"</b></summary>
<br>

A free Apple ID can create 10 App IDs a week, and each app extension normally needs one. Before installing, set **App Extensions** to **Keep, Use Main Profile** or **Remove Extensions**.
</details>

<details>
<summary><b>"Certificate limit reached"</b></summary>
<br>

Free Apple IDs get only a few development certificates. If you have a certificate from SideStore or another tool, tap **Use a Certificate I Have** to sign with it and revoke nothing. Otherwise AltLoad asks which one to revoke, and apps signed with it elsewhere stop opening until they're signed again.
</details>

<details>
<summary><b>A store won't download</b></summary>
<br>

If a store's sources are all down, get its IPA another way and use **IPA from Files** in the Install tab's **+** menu.
</details>

## Documentation

| Guide | What's in it |
| :-- | :-- |
| [FAQ](docs/FAQ.md) | Passwords, limits, revocation, and how AltLoad differs from AltStore and SideStore |
| [Sources](docs/SOURCES.md) | Adding sources, updates, and the source fields AltLoad reads |
| [Troubleshooting](docs/TROUBLESHOOTING.md) | Errors and what to do about them |
| [How it works](docs/HOW-IT-WORKS.md) | Pairing, the tunnel, signing and installing, step by step |
| [altpair](https://github.com/mirazbakis/AltPair) | Installing AltLoad with your Apple ID, without a computer |
| [Contributing](CONTRIBUTING.md) | Building, the project layout and pull requests |

## Building

You need Xcode, Rust with the `aarch64-apple-ios` and `aarch64-apple-ios-sim` targets, and XcodeGen.

```sh
make test   # Rust tests for the core and altpair
make ipa    # build/AltLoad.ipa, ad-hoc signed like the release builds
make sim    # a Simulator build
```

See [Contributing](CONTRIBUTING.md) before opening a pull request.

| Path | Contents |
| :-- | :-- |
| `ios/` | The SwiftUI app, Live Activity extension and translations |
| `core/` | The Rust core for pairing, the device tunnel, sign-in, signing and installing |
| `altpair/` | AltLoad's own tools that install it with your Apple ID, no computer. See its [README](https://github.com/mirazbakis/AltPair) |
| `site/` | The install page on GitHub Pages |
| `signing/` | Scripts and certificate packs for the signed installs |
| `docs/` | Guides, [How it works](docs/HOW-IT-WORKS.md) and release notes |

## License

AltLoad is source-available under its own license (version 6.0). You can read it, change it, build it for yourself and reuse parts in non-commercial projects with the credit *"Based on AltLoad by mirazbakis"*. Builds may only be distributed through this repository and the official website. See [LICENSE.md](LICENSE.md).

Report security issues as described in [SECURITY.md](SECURITY.md). Using AltLoad means agreeing to the [Terms of Service](https://altload.org/terms.html). AltLoad isn't affiliated with Apple or with any app it installs.

See [ACKNOWLEDGMENTS.md](ACKNOWLEDGMENTS.md) for the projects AltLoad relies on, and [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) for licenses.
