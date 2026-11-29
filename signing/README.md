# Signed OTA installs

Signs the latest **non-beta** AltLoad release with your own certificates and
publishes a tap-to-install page to GitHub Pages — one **Install** button per cert
pack, each signed and labelled with the app id taken from its own profile.

```
signing/
  certs/<N>/*.p12                signing certificate + private key   (one folder per cert)
  certs/<N>/*.mobileprovision    ad-hoc provisioning profile (sets the app id)
  certs/<N>/password.txt         password of the .p12
  scripts/sign-pack.sh           sign one IPA with one pack (keychain, identity, rcodesign fallback)
  scripts/resign.sh              re-sign + rewrite bundle id
  scripts/build-manifest.sh      per slot: copy IPA + write manifest.plist + meta.txt
  scripts/build-site.sh          copy site/ into _site + write installs/index.json
site/
  index.html  terms.html  assets/  AltLoad.png  AltLoadDNS.mobileconfig
.github/workflows/sign-ota.yml   every pack → the install page (macOS runner)
.github/workflows/sign-ipa.yml   any IPA, one pack → a downloadable artifact
```

## How it runs

1. Downloads `https://github.com/mirazbakis/AltLoad/releases/latest/download/AltLoad.ipa`.
   `releases/latest` is the latest **non-prerelease** release, so beta/rc and the
   `nightly` tag are excluded automatically.
2. For each `signing/certs/<N>/`, imports the cert into a throwaway keychain, reads the
   **app id from that pack's `.mobileprovision`**, and re-signs the IPA under it (the
   widget becomes `<app id>.<suffix>`). A wildcard profile (`TEAM.*`) has no single app
   id, so it falls back to `com.mirazbakis.altload<N>`. Writes
   `_site/installs/altload<N>/{app.ipa,manifest.plist}`.
3. Builds `_site/installs/index.json`; `site/index.html` fetches it and renders a button
   per slot — **labelled with the app id** — pointing at `itms-services://…/manifest.plist`.
4. Deploys `_site` to GitHub Pages at `https://altload.org/`.

Triggers: **Actions → "Sign IPAs & Deploy OTA" → Run workflow**, any push under
`signing/**`, `site/**` or the workflow file, every published release, and once a
week (Monday 04:17 UTC) so the signatures, every `manifest.plist` and
`installs/index.json` are refreshed without anyone doing anything.

## Signing any IPA

**Actions → "Sign IPA" → Run workflow** takes an IPA link, a pack number and an
optional new bundle id. It signs the IPA with that pack and uploads `app.ipa` and
`manifest.plist` as the `signed-ipa` artifact. It doesn't touch the site.

## One-time setup

1. **Pages source must be GitHub Actions.**
   Settings → Pages → Build and deployment → **Source: GitHub Actions**. (If it is
   currently "Deploy from a branch", switch it, or the deploy step fails.)
2. **Password.** Each pack's `password.txt` holds its `.p12` password. If that's missing
   or doesn't work, the repo secret `P12_PASSWORD` is tried (default `1`).
3. Push, then run the workflow.

## Note on committed keys

The `.p12` files and their password are committed to this **public** repo on purpose
(owner's choice). Anyone can download them and sign with these identities.
