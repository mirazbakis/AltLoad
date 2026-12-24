#!/usr/bin/env bash
#
# Print the OTA slot title for one cert pack as "<certificate name> (<app id>)",
# read from the pack's provisioning profile at build time. The runner reads it;
# no one has to open the cert by hand. Used by sign-ota.yml as the title passed
# to build-manifest.sh, so each install button shows who signed it and the app id.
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

OPENSSL="$(brew --prefix openssl@3 2>/dev/null)/bin/openssl"
[ -x "$OPENSSL" ] || OPENSSL=openssl

python3 - "$TMP/p.plist" "$OPENSSL" <<'PY'
import plistlib, subprocess, sys

plist_path, openssl = sys.argv[1], sys.argv[2]
try:
    prof = plistlib.load(open(plist_path, "rb"))
except Exception:
    print("AltLoad"); sys.exit(0)

appid = prof.get("Entitlements", {}).get("application-identifier", "") or ""
bundle_id = appid.split(".", 1)[1] if "." in appid else ""

name = ""
certs = prof.get("DeveloperCertificates") or []
if certs:
    der = certs[0]
    der = getattr(der, "data", der)
    try:
        out = subprocess.run(
            [openssl, "x509", "-inform", "DER", "-noout", "-subject",
             "-nameopt", "multiline,utf8"],
            input=bytes(der), capture_output=True).stdout.decode("utf-8", "replace")
        for line in out.splitlines():
            line = line.strip()
            if line.lower().startswith("commonname"):
                name = line.split("=", 1)[1].strip()
                break
    except Exception:
        name = ""

name = name or "AltLoad"
if bundle_id and not bundle_id.endswith("*"):
    print(f"{name} ({bundle_id})")
else:
    print(name)
PY
