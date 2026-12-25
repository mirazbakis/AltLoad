#!/usr/bin/env bash
#
# Print the OTA slot title for one cert pack as "<team name> (<app id>)", read
# from the pack's provisioning profile at build time. The runner reads it; no one
# has to open the cert by hand. Used by sign-ota.yml as the title passed to
# build-manifest.sh, so each install button shows whose team signed it and the app id.
#
# Usage: cert-label.sh <pack_dir>
# Falls back to "AltLoad" if anything can't be read.

set -uo pipefail

PACK_DIR="${1%/}"
shopt -s nullglob
profiles=( "$PACK_DIR"/*.mobileprovision )
PROFILE="${profiles[0]:-}"
[ -n "$PROFILE" ] || { echo "AltLoad"; exit 0; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

if ! security cms -D -i "$PROFILE" > "$TMP/p.plist" 2>/dev/null; then
  echo "AltLoad"; exit 0
fi

python3 - "$TMP/p.plist" <<'PY'
import plistlib, sys

try:
    prof = plistlib.load(open(sys.argv[1], "rb"))
except Exception:
    print("AltLoad"); sys.exit(0)

appid = prof.get("Entitlements", {}).get("application-identifier", "") or ""
bundle_id = appid.split(".", 1)[1] if "." in appid else ""
# One line: meta.txt holds one value per line.
name = " ".join(str(prof.get("TeamName") or "").split()) or "AltLoad"
if bundle_id and not bundle_id.endswith("*"):
    print(f"{name} ({bundle_id})")
else:
    print(name)
PY
