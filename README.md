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

- **Built for speed.** Sign-in, the device link and unpacking run at the same time. Apps upload over four connections at once, and slow servers are skipped
- **Refreshes in seconds.** AltLoad renews the profile in place instead of downloading and reinstalling the app
- **Nobody else's certificate.** Yours is reused, and when you're out of them AltLoad can sign with SideStore's instead of revoking it
- **Any app, not just stores.** IPAs from Files, links and sources, with Increased Memory Limit and per-app entitlements
- **JIT built in.** One tap, Siri or the Home Screen, with scripts
- **31 Shortcuts actions.** Automate refreshes, installs, locations, routes and pairing files
- **Works where you are.** Wi-Fi or mobile data (beta), and it can install onto a friend's iPhone too
- **Fixes what others leave broken.** SideStore's 503 at sign-in is handled when you install it, or on one you already have
- **Install it yourself, too.** [altpair](https://github.com/mirazbakis/AltPair) puts AltLoad on your iPhone with one command and your own Apple ID, guided step by step
- **25 languages**, free, with no ads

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

**4. Install more apps (optional).** In the Install tab's **…** menu, open **Sources** to add an AltStore-format source and install its apps, or **Install IPA from Files** for an IPA you have. See [Sources](docs/SOURCES.md).

## Features

**Installing and signing**
- **Stores:** AltStore Classic and Beta, SideStore and SideStore + LiveContainer, stable or nightly. Also Husk, UTM, MeloNX and Madeira
- **Your own apps:** sign and install any IPA from Files or from a link
- **Customize an IPA:** change its name, icon, bundle ID, version and Info.plist, add `.dylib` and `.deb` tweaks, take parts out, force Liquid Glass on or off, and save the result as an IPA. Only for IPAs you add, never the built-in stores
- **Another iPhone:** pair a friend's iPhone on iOS 27 and install on it from yours
- **Sources:** add AltStore-format sources from an https, `altstore://` or `sidestore://` link or a .json file, browse their apps, read release notes, install older versions, and see when an update is out
- **More source formats:** ESign, Scarlet and plain app lists work too
- **Deactivate and activate:** take an app off the iPhone to free one of a free Apple ID's slots. AltLoad saves its data first and puts it back when you activate it again
- **Developer team:** pick which team signs, if your Apple ID belongs to more than one
- **Several Apple IDs:** save more than one and switch when you sign in. Each app remembers the Apple ID that signed it
- **Certificate name:** choose the name AltLoad gives the development certificate it requests, in Settings
- **Another app's certificate:** sign with one SideStore, AltStore or a computer tool already made on your Apple ID instead of revoking it. SideStore hands its certificate over; otherwise import a .p12 or just the private key
- **Entitlements:** IPAs you add get Increased Memory Limit by themselves, plus per-app capabilities, presets for emulators and network tools, and what the last profile actually granted

**Pairing and refresh**
- **Renew in place:** a refresh can get a new profile instead of downloading and reinstalling the app
- **Downloads that carry on:** one that breaks off, or stops because AltLoad was closed, goes on from where it was
- **My Apps:** every sideloaded app and when it expires
- **Mobile data (beta):** without Wi-Fi, connect in Airplane Mode, then go on with mobile data
- **On-device pairing:** on iOS 27, pair by entering a code from your Dynamic Island
- **On-device AltServer:** AltStore finds AltLoad the way it finds a computer, and it can stay running in the background
- **AltStore without AltServer:** AltLoad leaves this iPhone's pairing file where AltStore 2.3.1 and later look for it, so AltStore can refresh by itself
- **Automatic refresh:** refreshes apps before they expire and re-signs revoked ones in the background, with the tunnel on and the password saved
- **Pairing files:** place this iPhone's pairing file in SideStore, StikDebug and other sideloaded apps

**JIT and tools**
- **JIT:** open apps with JIT from Tools, Shortcuts, Siri or the Home Screen. Pin the ones you use, run scripts, and take requests from links, `stikjit://` ones from apps like LiveContainer included
- **Shortcuts:** actions to refresh, install, set the location or play a route, check the VPN, place pairing files, fix SideStore's sign-in and more
- **Links:** `altload://install?url=…`, `altload://source?url=…`, `altload://refresh`, `altload://pair`, `altload://jit`, `altload://location`, `altload://certificates` and more
- **Location:** simulate a place, save places, and play routes from GPX, KML, GeoJSON, CSV and text files
- **More tools:** certificates (with password-protected .p12 export), App IDs, and app extension options
- **Fix My Connection:** one button in Settings checks the internet, VPN, pairing, Developer Mode, Apple ID and anisette server, and helps fix what's wrong
- **Backup and restore:** save your settings, sources and Apple ID emails to a file and bring them back later. Passwords, certificates and pairing files are never in it
- **Logs and reports:** in Settings, see what AltLoad did, copy a report when something fails, or open a filled-in GitHub issue with **Report a Problem**. Emails are masked and passwords are never logged

**Languages:** English, Chinese (Simplified and Traditional), French, German, Indonesian, Italian, Japanese, Korean, Portuguese (Brazil), Russian, Spanish, Turkish and Vietnamese.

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

The pairing service answered, but the next connection stalled. Turn AltLoad off and on in WireGuard, wait a few seconds and try again. AltLoad 1.8.0 and later set up one connection at a time, so an install and the JIT tab no longer stall each other.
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

If a store's sources are all down, get its IPA another way and use **Install IPA from Files** in the Install tab's **…** menu.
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
