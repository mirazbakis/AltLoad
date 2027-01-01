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

**[What it does](#what-it-does) · [Requirements](#requirements) · [Get AltLoad](#get-altload) · [First steps](#first-steps) · [Using AltLoad](#using-altload) · [Privacy](#your-apple-id-and-your-privacy) · [Help](#when-something-goes-wrong) · [Building](#for-developers)**

English · [简体中文](README.zh-Hans.md) · [Русский](README.ru.md) · [Français](README.fr.md) · [한국어](README.ko.md) · [Türkçe](README.tr.md)

</div>

> [!CAUTION]
> **altload.org** and this repository are the only official sources. AltLoad is free and handles your Apple ID password and pairing data, so a copy from anywhere else could be modified to steal them. Already used one? Delete it and change your Apple ID password at [account.apple.com](https://account.apple.com).

## Your iPhone is all you need

**Pair it once, sign in once, and AltLoad takes it from there.** It signs apps with your own Apple ID, installs them, and can renew them by itself before they run out. No cable, no waiting for a computer, no certificate that stops working overnight.

<table>
<tr>
<td width="25%" align="center"><b>0</b><br><sub>computers needed on iOS 27</sub></td>
<td width="25%" align="center"><b>Seconds</b><br><sub>to refresh an app, with no reinstall</sub></td>
<td width="25%" align="center"><b>31</b><br><sub>Shortcuts actions to automate it</sub></td>
<td width="25%" align="center"><b>80</b><br><sub>languages</sub></td>
</tr>
</table>

- **For your friends as well.** Install apps on a friend's iPhone from yours. They need no computer either
- **Works with a free Apple ID.** A paid one works too, and its apps last much longer
- **Works with AltStore.** AltLoad is an AltServer too, so AltStore can refresh without a computer
- **Free, with no ads.** Your password goes to Apple only

## What it does

<table>
<tr>
<td width="33%" valign="top"><img src="docs/assets/icons/install.svg" width="56" alt=""><br><b>Install anything</b><br><sub>Stores, emulators, sources, links and your own IPAs, one by one or in a queue</sub></td>
<td width="33%" valign="top"><img src="docs/assets/icons/friend.svg" width="56" alt=""><br><b>Your friends' iPhones too</b><br><sub>Pair a friend's iPhone on iOS 27 and install a store or an IPA on it, straight from yours</sub></td>
<td width="33%" valign="top"><img src="docs/assets/icons/refresh.svg" width="56" alt=""><br><b>Refresh in seconds</b><br><sub>A new profile in place, no reinstall. By itself, before apps expire</sub></td>
</tr>
<tr>
<td width="33%" valign="top"><img src="docs/assets/icons/signing.svg" width="56" alt=""><br><b>Your own certificate</b><br><sub>Signed with your Apple ID, free or paid. Nobody else can revoke it for everyone</sub></td>
<td width="33%" valign="top"><img src="docs/assets/icons/customize.svg" width="56" alt=""><br><b>Make it yours</b><br><sub>Name, icon, tweaks, bundle ID, entitlements and more, kept with every update</sub></td>
<td width="33%" valign="top"><img src="docs/assets/icons/jit.svg" width="56" alt=""><br><b>JIT built in</b><br><sub>One tap, Siri or the Home Screen, with scripts and LiveContainer support</sub></td>
</tr>
<tr>
<td width="33%" valign="top"><img src="docs/assets/icons/data.svg" width="56" alt=""><br><b>Keep your data</b><br><sub>Back up an app, or take it off the iPhone and bring it back as you left it</sub></td>
<td width="33%" valign="top"><img src="docs/assets/icons/location.svg" width="56" alt=""><br><b>Set your location</b><br><sub>Places, routes with several stops, and GPX, KML or GeoJSON files</sub></td>
<td width="33%" valign="top"><img src="docs/assets/icons/history.svg" width="56" alt=""><br><b>Go back a version</b><br><sub>Every version you installed, one tap away while AltLoad or a source still has it</sub></td>
</tr>
<tr>
<td width="33%" valign="top"><img src="docs/assets/icons/shortcuts.svg" width="56" alt=""><br><b>Automate it</b><br><sub>31 Shortcuts actions, Siri, links, widgets and reminders</sub></td>
<td width="33%" valign="top"><img src="docs/assets/icons/help.svg" width="56" alt=""><br><b>Know what went wrong</b><br><sub>One button checks your setup, and crash reports say in plain words why an app closed</sub></td>
<td width="33%" valign="top"><img src="docs/assets/icons/logs.svg" width="56" alt=""><br><b>Watch an app live</b><br><sub>Read what an app writes to the log while you use it, then filter and share it</sub></td>
</tr>
</table>

Every feature is listed under [All features](#all-features).

## Requirements

| iOS | Works | Pairing |
| :-- | :-- | :-- |
| **27 and later** | Yes | On the iPhone, with no computer |
| **26.4 to 26.x** | Yes | Import a remote pairing file made once on a computer with [iloader](https://github.com/nab138/iloader) or [idevice_pair](https://github.com/jkcoxson/idevice_pair) |
| **17.4 to 26.3** | Yes | Import a pairing file made once on a computer with either tool |
| **17.3 and earlier** | No | Not supported |

You also need:

- **An Apple ID.** With a free one, apps last 7 days and you can have 3 at once. With a paid developer account, they last a year
- **Developer Mode,** turned on in **Settings › Privacy & Security › Developer Mode**
- **[WireGuard](https://apps.apple.com/app/wireguard/id1441195209)** from the App Store. It runs the "AltLoad" tunnel, which lets the iPhone connect to itself. [Why it's needed](docs/FAQ.md#why-does-it-need-wireguard)
- **The AltLoad DNS profile,** needed for every install route. You get it at [altload.org](https://altload.org/)

## Get AltLoad

Pick one route. Whichever you choose, the apps AltLoad installs afterwards are signed with your own Apple ID.

| Route | Best for | How |
| :-- | :-- | :-- |
| **[Apple ID Install](https://altload.org/altpair/)** | Your own certificate from the start, on iOS 27 and later | [altpair](https://github.com/mirazbakis/AltPair) runs in the free a-Shell mini app and signs AltLoad on your iPhone |
| **[Direct Install](https://altload.org/direct)** | The fastest start | Open the page in Safari, add the DNS profile and tap install. It uses a shared certificate, so it can be revoked |
| **[AltStore or SideStore](https://altdirect.app/?url=https://raw.githubusercontent.com/mirazbakis/AltLoad/main/source.json)** | You already run one | Add the source and get updates there |
| **[Your own signer](https://github.com/mirazbakis/AltLoad/releases/latest)** | You sign IPAs yourself | Download `AltLoad.ipa` from the latest release |

If AltLoad won't open, trust its developer in **Settings › General › VPN & Device Management**.

## First steps

**1. Pair your iPhone.** You do this once. If you used Apple ID Install, it's done already.

- **iOS 27 and later:** open **Tools › Pair** in AltLoad, then go to **Settings › Privacy & Security › Developer Mode › Pair with AltLoad** and enter the code
- **iOS 17.4 to 26:** tap **Import Pairing File** in **Tools › Pair** and choose the file you made on a computer

**2. Turn on the tunnel.** AltLoad adds it to WireGuard from **Settings › VPN**, or from the VPN step on the Install tab. Switch **AltLoad** on in WireGuard.

**3. Install a store.** Choose one on the **Install** tab and sign in with your Apple ID.

**4. Add more apps.** The Install tab's **+** menu has **IPA from Files**, **IPA from Link** and **Sources**.

## Using AltLoad

### Keep apps from expiring

With automatic refresh on, AltLoad renews apps before they run out. It needs the tunnel on and your password saved. A refresh usually only swaps the profile, so it takes seconds and your data stays. You can also use **Refresh All**, a Shortcut, or AltStore, which finds AltLoad the way it finds a computer.

### Install on a friend's iPhone

Your friend's iPhone needs iOS 27 with Developer Mode on, and the same Wi-Fi as yours or your Personal Hotspot.

1. Open **Tools › Another iPhone** and tap **Pair Another iPhone**.
2. On the other iPhone, open **Settings › Privacy & Security › Developer Mode** and tap **Pair with AltLoad**. Enter the code your iPhone shows.
3. Sign in with an Apple ID, choose a store or an IPA, and install.

### Turn on JIT

Open **Tools › JIT** and choose the app. Siri, Shortcuts, a Home Screen shortcut and links can do it too. Apps inside LiveContainer work as well.

### Automate with Shortcuts

AltLoad has 31 actions. The main ones:

| For | Actions |
| :-- | :-- |
| **Apps** | Refresh All Apps, Refresh App, Get Apps, Get Days Left |
| **Installing** | Install Store, Install IPA, Install IPA from Link, Add Source |
| **JIT** | Enable JIT, Open App with JIT |
| **Location** | Set Location, Go to Saved Place, Travel to Place, Play Route, Reset Location |
| **Setup** | Turn On AltLoad VPN, Is the AltLoad VPN On, Place Pairing File, Fix SideStore Sign-In |

Siri knows a few by voice, such as *"Refresh my apps with AltLoad"* and *"Reset my location with AltLoad"*.

### Open AltLoad from a link

| Link | What it does |
| :-- | :-- |
| `altload://install?url=…` | Shows an IPA for review before anything downloads |
| `altload://source?url=…` | Offers to add a source |
| `altload://enable-jit?bundle-id=…` | Asks to turn on JIT for an app. `stikjit://enable-jit` links work too |
| `altload://refresh` | Starts a refresh right away |
| `altload://pair`, `jit`, `location`, `certificates`, `portal`, `app-ids`, `apps` | Opens that tool |

Percent-encode an address you put after `url=`.

## All features

<details>
<summary><img src="docs/assets/icons/install.svg" width="20" align="top" alt=""> <b>Install</b></summary>
<br>

- **Stores:** AltStore Classic and Beta, SideStore and SideStore + LiveContainer, stable or nightly. Also Husk, UTM, MeloNX and Madeira
- **Your own IPAs:** from Files, a link, or another app's share sheet. They get Increased Memory Limit by themselves
- **Sources:** add AltStore, ESign, Scarlet and plain app lists. App pages have screenshots, permissions, release notes and older versions
- **News:** posts from your sources on one page
- **Checks before installing:** size, version, bundle ID and SHA-256 compared with the source, and what the app may ask for
- **History:** every version you installed, and a way back to it
- **Queue:** pick several apps and install them one after another
- **A friend's iPhone:** pair another iPhone on iOS 27 and install a store or your own IPA on it from yours
- **In the Dynamic Island:** how far an install is, and when it needs you. It goes on while you use another app
- **Says early what can't work:** an app that needs a newer iOS or more space stops before it's signed

</details>

<details>
<summary><img src="docs/assets/icons/customize.svg" width="20" align="top" alt=""> <b>Customize</b></summary>
<br>

- **Make it yours:** change an IPA's name, icon, bundle ID, version, Info.plist and entitlements, or force Liquid Glass on or off
- **Tweaks:** add `.dylib`, `.deb` and `.zip` tweaks, frameworks and extensions, and take out the parts you don't need
- **URL schemes:** add your own, to tell two copies of an app apart
- **Look inside:** an IPA's files, Info.plist, entitlements and libraries
- **Export:** save the changed app, or the signed one, as an IPA
- **Stores too:** SideStore, AltStore and the others keep your changes with every update

</details>

<details>
<summary><img src="docs/assets/icons/refresh.svg" width="20" align="top" alt=""> <b>Refresh</b></summary>
<br>

- **Renew in place:** a new profile in seconds, with no reinstall
- **AltLoad too:** signed with your own Apple ID, it refreshes and updates itself like any other app
- **Automatic refresh:** renews apps before they expire and signs revoked ones again, with the tunnel on and the password saved
- **Notes:** write a line about an app, shown under its name
- **Progress for every app** while it's refreshed, right in the list
- **Skip an update** you don't want, until there's a newer one
- **Refresh All, Update All**, a refresh history, and notifications before an app expires or when it has an update
- **Widgets:** the days your apps have left, on the Home Screen and Lock Screen. For an AltLoad signed with your own Apple ID
- **AltServer on your iPhone:** AltStore finds AltLoad the way it finds a computer

</details>

<details>
<summary><img src="docs/assets/icons/data.svg" width="20" align="top" alt=""> <b>Your apps and their data</b></summary>
<br>

- **App data backups:** save an app's data, restore it, or move it as a `.zip`
- **Deactivate and activate:** free one of a free Apple ID's 3 places and get the app back later with its data
- **Pairing files:** put this iPhone's pairing file in SideStore, StikDebug and other apps

</details>

<details>
<summary><img src="docs/assets/icons/signing.svg" width="20" align="top" alt=""> <b>Signing and your Apple ID</b></summary>
<br>

- **Developer Portal:** see and manage certificates, App IDs, devices, app groups and profiles
- **Several Apple IDs and teams:** each app remembers the one that signed it
- **Certificates you already have:** sign with the one from SideStore, AltStore or a computer tool instead of revoking it
- **Export:** a password-protected `.p12` and your `.mobileprovision`
- **Entitlements:** per-app capabilities, with presets for emulators and network tools

</details>

<details>
<summary><img src="docs/assets/icons/jit.svg" width="20" align="top" alt=""> <b>JIT, location and Shortcuts</b></summary>
<br>

- **JIT:** from Tools, Shortcuts, Siri, the Home Screen or a link, `stikjit://` included. It follows LiveContainer when that opens itself again. Pin your apps and run scripts
- **Location:** simulate a place, save favourites, plan a route with several stops, pause it, choose how it ends, and play routes from GPX, KML, GeoJSON, CSV and text files. It can stop by itself after a while
- **Shortcuts:** refresh, install, set the location, check the VPN, place pairing files, fix SideStore's sign-in and more
- **Links:** `altload://install?url=…`, `altload://source?url=…`, `altload://refresh`, `altload://portal`, `altload://jit` and more

</details>

<details>
<summary><img src="docs/assets/icons/help.svg" width="20" align="top" alt=""> <b>Setup and help</b></summary>
<br>

- **Pair on the iPhone:** on iOS 27, enter a code from your Dynamic Island. No computer
- **Fix My Connection:** checks the internet, VPN, pairing, Developer Mode, Apple ID and anisette server, and helps fix what's wrong
- **Live Logs:** what an app writes while it runs, for one app or all of them
- **This iPhone:** battery health and charge cycles, free storage, and a restart
- **No VPN at home:** for routers set up to send 10.7.0.1 back to the iPhone
- **Crash Reports:** which of your apps crashed, why in plain words, and the report to share with its developer
- **Error help and connection details:** what an error means, and what AltLoad sees on your network
- **Without the VPN (beta):** only for pairing files made on a computer, for example with iloader. AltLoad then connects over Wi-Fi or Personal Hotspot by itself. If you paired in AltLoad itself, you still need the VPN
- **Server Status:** which anisette servers answer right now, and how fast
- **Appearance:** AltLoad's color and sounds
- **Mobile data (beta):** connect with Airplane Mode or two Shortcuts when there's no Wi-Fi
- **Backup and restore:** your settings and sources in a file, with your Apple ID passwords only if you turn that on, locked with a password you choose. A separate, locked account file moves your Apple IDs to another iPhone
- **Logs:** copy a report or open a filled-in GitHub issue. Emails are masked and passwords are never logged

</details>

## Your Apple ID and your privacy

- **Your password goes to Apple only.** If you save it, it stays in this iPhone's Keychain
- **The anisette server never sees it.** That server only supplies data Apple's sign-in asks for
- **AltStore and SideStore can be signed in for you,** on your iPhone. Turn that off when you install one if you'd rather do it yourself
- **No analytics and no AltLoad account.** Logs stay on your iPhone until you share them, with emails masked and passwords never written down
- **The code is public,** so anyone can check all of this

This is true of the builds from **altload.org** and this repository. Nobody can promise it for a copy from anywhere else.

## When something goes wrong

1. Run **Settings › Fix My Connection**. It checks everything an install needs and shows how to fix what's wrong.
2. Look for your error below, or in the full [Troubleshooting](docs/TROUBLESHOOTING.md) guide.
3. Still stuck? Tap **Copy** in **Settings › Logs**, or **Copy Log** on the error screen, and paste it into an [issue](https://github.com/mirazbakis/AltLoad/issues). You can also ask on [Discord](https://discord.gg/KZQFCpcrss).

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

Leave **Settings › Anisette** on **Automatic**. If sign-in still fails, tap **Reset Anisette Data** and try again a few minutes later. If AltLoad says Apple's sign-in server is busy (503), wait about 10 minutes.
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

## For developers

You need Xcode, Rust with the `aarch64-apple-ios` and `aarch64-apple-ios-sim` targets, and XcodeGen.

```sh
make test   # Rust tests for the core and altpair
make ipa    # build/AltLoad.ipa, ad-hoc signed like the release builds
make sim    # a Simulator build
```

| Path | Contents |
| :-- | :-- |
| `ios/` | The SwiftUI app, Live Activity extension and translations |
| `core/` | The Rust core for pairing, the device tunnel, sign-in, signing and installing |
| `altpair/` | AltLoad's own tools that install it with your Apple ID, no computer. See its [README](https://github.com/mirazbakis/AltPair) |
| `site/` | The install page on GitHub Pages |
| `signing/` | Scripts and certificate packs for the signed installs |
| `docs/` | Guides, [How it works](docs/HOW-IT-WORKS.md) and release notes |

Issues and pull requests are welcome. Read [Contributing](CONTRIBUTING.md) before opening a pull request, and report security issues as described in [SECURITY.md](SECURITY.md).

## License

AltLoad is source-available under its own license (version 6.0). You can read it, change it, build it for yourself and reuse parts in non-commercial projects with the credit *"Based on AltLoad by mirazbakis"*. Builds may only be distributed through this repository and the official website. See [LICENSE.md](LICENSE.md).

Using AltLoad means agreeing to the [Terms of Service](https://altload.org/terms.html). AltLoad isn't affiliated with Apple or with any app it installs.

See [ACKNOWLEDGMENTS.md](ACKNOWLEDGMENTS.md) for the projects AltLoad relies on, and [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) for licenses.
