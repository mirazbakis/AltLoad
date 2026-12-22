#!/usr/bin/env python3
#
# Write the AltStore / SideStore source (source.json, kept at the repo root and
# served from raw.githubusercontent.com).
# Lists every stable (non-prerelease) GitHub release that has an AltLoad.ipa,
# newest first, pointing at the official release download. App info
# (bundle id, privacy strings) is read from the given IPA. The minimum iOS is
# MIN_IOS, not the IPA's: pairing on the device needs iOS 27.
#
# The other apps in OTHERS are read from their own newest releases. News is the
# newest AltLoad release, then what's in signing/source-news.json.
#
# Usage:
#   build-source.py <ipa> <out_dir>
#
# Reads GITHUB_REPOSITORY (default mirazbakis/AltLoad) and, if set,
# GITHUB_TOKEN for the releases API.

import json
import os
import plistlib
import re
import sys
import tempfile
import urllib.request
import zipfile

IPA, OUT_DIR = sys.argv[1], sys.argv[2]
REPO = os.environ.get("GITHUB_REPOSITORY", "mirazbakis/AltLoad")
RAW = f"https://raw.githubusercontent.com/{REPO}/main"
ASSET = "AltLoad.ipa"
MIN_IOS = "27.0"


def app_info(ipa):
    with zipfile.ZipFile(ipa) as z:
        name = next(n for n in z.namelist()
                    if re.fullmatch(r"Payload/[^/]+\.app/Info\.plist", n))
        return plistlib.loads(z.read(name))


def releases(repo=REPO):
    req = urllib.request.Request(
        f"https://api.github.com/repos/{repo}/releases?per_page=100",
        headers={"Accept": "application/vnd.github+json"})
    if os.environ.get("GITHUB_TOKEN"):
        req.add_header("Authorization", f"Bearer {os.environ['GITHUB_TOKEN']}")
    with urllib.request.urlopen(req) as r:
        return json.load(r)


# Other apps by mirazbakis. Prereleases count for the ones with no other release.
OTHERS = [
    {
        "repo": "mirazbakis/iContain",
        "asset": "iContain.ipa",
        "name": "iContain",
        "subtitle": "Apps inside one app, Simulator builds too.",
        "description": "iContain runs apps inside itself, without installing them, including builds made for the "
                       "iOS Simulator. Every app in it shares iContain's one App ID, so a free Apple ID's limits "
                       "don't apply to them. Try an app as another iPhone or iPad, simulate its location, and give "
                       "it more memory.",
        "icon": "https://raw.githubusercontent.com/mirazbakis/iContain/main/docs/assets/icon.png",
        "tint": "#4F7FF0",
        "category": "developer",
    },
    {
        "repo": "mirazbakis/Odysseus",
        "asset": "Odysseus.ipa",
        "name": "Odysseus",
        "subtitle": "An on-device app store and signer.",
        "description": "Odysseus combines every app from your sources into one catalog, signs apps on your iPhone "
                       "with your own certificate or your Apple ID, and installs them. It's based on Feather and "
                       "FreeSign, under the GPL-3.0. These are nightly builds.",
        "icon": "https://raw.githubusercontent.com/mirazbakis/Odysseus/master/Images/logo.png",
        "tint": "#5B7DB8",
        "category": "utilities",
    },
]


def other_app(app):
    found = [(rel, a) for rel in releases(app["repo"]) if not rel["draft"]
             for a in rel["assets"] if a["name"] == app["asset"]]
    found = [f for f in found if not f[0]["prerelease"]] or found[:1]
    versions, newest = [], None
    for rel, asset in found[:10]:
        with tempfile.TemporaryDirectory() as folder:
            ipa = os.path.join(folder, app["asset"])
            urllib.request.urlretrieve(asset["browser_download_url"], ipa)
            info = app_info(ipa)
        newest = newest or info
        versions.append({
            "version": info["CFBundleShortVersionString"],
            "buildVersion": info["CFBundleVersion"],
            # A nightly keeps its release and gets a new file.
            "date": asset["updated_at"] if rel["prerelease"] else rel["published_at"],
            "localizedDescription": (rel.get("body") or "").strip() or app["name"],
            "downloadURL": asset["browser_download_url"],
            "size": asset["size"],
            "minOSVersion": info["MinimumOSVersion"],
        })
    if not versions:
        raise ValueError(f"no release with {app['asset']}")
    return {
        "name": app["name"],
        "bundleIdentifier": newest["CFBundleIdentifier"],
        "developerName": "mirazbakis",
        "subtitle": app["subtitle"],
        "localizedDescription": app["description"],
        "iconURL": app["icon"],
        "tintColor": app["tint"],
        "category": app["category"],
        "versions": versions,
        "appPermissions": {
            "entitlements": [],
            "privacy": {k: v for k, v in newest.items() if k.endswith("UsageDescription")},
        },
    }


def news(newest, bundle_id):
    """The newest release first, then the written ones."""
    text = [line.strip() for line in newest["localizedDescription"].splitlines()]
    caption = next((line for line in text if line and line[0] not in "#-*<"), "A new version is out.")
    here = os.path.dirname(os.path.abspath(__file__))
    with open(os.path.join(here, "..", "source-news.json")) as f:
        written = json.load(f)
    return [{
        "identifier": f"altload-{newest['version']}",
        "title": f"AltLoad {newest['version']}",
        "caption": caption,
        "date": newest["date"][:10],
        "tintColor": "#4C8DFF",
        "imageURL": f"{RAW}/docs/assets/news/altload.png",
        "url": f"https://github.com/{REPO}/releases/tag/v{newest['version']}",
        "appID": bundle_id,
        "notify": True,
    }] + written


info = app_info(IPA)

others = []
for app in OTHERS:
    try:
        others.append(other_app(app))
    except Exception as e:
        # Keep the entry from the last run rather than dropping the app for a while.
        print(f"!! {app['name']}: {e}", file=sys.stderr)
        root = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "source.json")
        with open(root) as f:
            others += [a for a in json.load(f)["apps"] if a["name"] == app["name"]]

versions = []
for rel in releases():
    if rel["draft"] or rel["prerelease"]:
        continue
    asset = next((a for a in rel["assets"] if a["name"] == ASSET), None)
    if not asset:
        continue
    version = rel["tag_name"].lstrip("v")
    v = {
        "version": version,
        "date": rel["published_at"],
        "localizedDescription": (rel.get("body") or "").strip() or f"AltLoad {version}",
        "downloadURL": asset["browser_download_url"],
        "size": asset["size"],
        "minOSVersion": MIN_IOS,
    }
    versions.append(v)

if not versions:
    sys.exit("No stable release with AltLoad.ipa found")

icon = f"{RAW}/docs/assets/logo.png"
source = {
    "name": "AltLoad",
    "identifier": "com.mirazbakis.altload.source",
    "subtitle": "AltLoad, iContain and Odysseus.",
    "description": "The official source for AltLoad, iContain and Odysseus by mirazbakis. "
                   "Builds come straight from their releases on GitHub.",
    "iconURL": icon,
    "website": f"https://github.com/{REPO}",
    "tintColor": "#4C8DFF",
    "featuredApps": [info["CFBundleIdentifier"]] + [a["bundleIdentifier"] for a in others],
    "apps": [{
        "name": "AltLoad",
        "bundleIdentifier": info["CFBundleIdentifier"],
        "developerName": "mirazbakis",
        "subtitle": "Your iPhone is the computer now.",
        "localizedDescription": "AltLoad pairs your iPhone with itself, signs AltStore, "
                                "SideStore or LiveContainer with your Apple ID, and installs it. "
                                "No Mac, no PC, no subscription.",
        "iconURL": icon,
        "tintColor": "#4C8DFF",
        "category": "developer",
        "versions": versions,
        "appPermissions": {
            "entitlements": [],
            "privacy": {k: v for k, v in info.items() if k.endswith("UsageDescription")},
        },
    }] + others,
    "news": news(versions[0], info["CFBundleIdentifier"]),
}

path = os.path.join(OUT_DIR, "source.json")
with open(path, "w") as f:
    json.dump(source, f, indent=2, ensure_ascii=False)
    f.write("\n")
print(f">> Wrote {path} with {len(versions)} version(s) and {len(others)} other app(s)")
