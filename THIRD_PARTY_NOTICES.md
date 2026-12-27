# Third-party notices

AltLoad includes or is derived from the following software. Each is used under the license reproduced below.

| Project | How AltLoad uses it | License |
|---|---|---|
| [StikPair](https://github.com/StephenDev0/StikPair) by StephenDev0 | On-device pairing flow, pairing host FFI, build scripts. Derived files: `ios/App/Core/Pairing/PairingController.swift`, `KeepAlive.swift`, `LocalNetworkAuthorization.swift`, `AppleTVDiscovery.swift`, `core/src/lib.rs`, `scripts/build-rust.sh` | StikPair License (MIT, Non-Commercial) |
| [idevice](https://github.com/jkcoxson/idevice) by Jackson Coxson | Device pairing, tunnel, AFC, installation_proxy, Developer Disk Image mounting, debugserver (JIT, including the JIT requests in `core/src/install/jit.rs`) and location simulation. `core/src/lib.rs` is derived from its `ffi/src/pairable_host.rs` | MIT |
| [isideload](https://github.com/nab138/isideload) by nab138 | Apple ID sign-in, developer services and code signing (compiled into builds, from the copy in `core/vendor/isideload` with one change) | MIT |
| [aes-gcm](https://crates.io/crates/aes-gcm) and [sha2](https://crates.io/crates/sha2) by the RustCrypto developers | Sealing the pairing file placed in AltStore Beta's bundle (`core/src/install/bundle.rs`), the same versions isideload uses | MIT OR Apache-2.0 |
| [ElleKit](https://github.com/tealbathingsuit/ellekit) by Évelyne Bélanger | The hooking library added to a custom IPA when one of its tweaks needs it (`ios/App/Resources/Tweaks`, with its license) | BSD 3-Clause |
| [tar](https://crates.io/crates/tar), [flate2](https://crates.io/crates/flate2), [lzma-rs](https://crates.io/crates/lzma-rs), [bzip2-rs](https://crates.io/crates/bzip2-rs) and [ruzstd](https://crates.io/crates/ruzstd) | Opening `.deb` tweaks | MIT (some also Apache 2.0) |
| [apple-codesign-quick](https://crates.io/crates/apple-codesign-quick) | Code signing, pulled in by isideload and statically linked into builds. You may modify it and relink AltLoad with your version; see LICENSE.md | LGPL-2.1-or-later |

Builds also include the Rust crates these projects depend on. Each is under its own license, mostly MIT and/or Apache-2.0. Run `cargo about generate` or `cargo license` in `core/` to see the full list.

AltLoad does **not** include or redistribute [AltStore](https://altstore.io), [WireGuard](https://www.wireguard.com/), [LocalDevVPN](https://github.com/jkcoxson/LocalDevVPN) or Apple's Developer Disk Image. AltStore is downloaded from its official source when you install it, WireGuard is the app the AltLoad tunnel runs in and is installed separately from the [App Store](https://apps.apple.com/app/wireguard/id1441195209) (AltLoad's end of the tunnel, `core/src/loopback.rs`, is its own code), LocalDevVPN is still supported if you have it installed from the App Store, and the Developer Disk Image is downloaded from [doronz88/DeveloperDiskImage](https://github.com/doronz88/DeveloperDiskImage) the first time you use JIT or Location. The same goes for the other apps in the store list, UTM, MeloNX and Madeira among them: each is downloaded from its own project's releases when you install it.

AltLoad's JIT request handling (`core/src/install/jit.rs`) speaks the request protocol used by the [StikDebug](https://github.com/StikDebug/StikDebug) project (AGPL-3.0). It is an independent implementation written for AltLoad, and no StikDebug code is included.

---

## StikPair License (MIT, Non-Commercial)

```
StikPair License (MIT, Non-Commercial)

Copyright (c) 2026 StephenDev0

Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files (the "Software"), to deal in
the Software for NON-COMMERCIAL purposes, including without limitation the rights
to use, copy, modify, merge, publish, and distribute copies of the Software, and
to permit persons to whom the Software is furnished to do so, subject to the
following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

COMMERCIAL USE of the Software — including, without limitation, selling it,
bundling it into a paid product or service, or otherwise using it to generate
revenue — is NOT permitted without prior written permission from the copyright
holder. For a commercial license, contact StephenDev0@outlook.com.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS
FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN
AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION
WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
```

---

## idevice (MIT)

```
Copyright 2026 Jackson Coxson

Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the “Software”), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED “AS IS”, WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
```

---

## isideload (MIT)

```
MIT License

Copyright (c) 2025 nab138

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```
