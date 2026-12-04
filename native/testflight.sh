#!/bin/bash
# Archive the iPad/iPhone app and upload it to App Store Connect (TestFlight).
#   ./testflight.sh
#
# Builds from a clean export of the last commit (git archive HEAD), never the working
# tree, so the band's songs.js and midi/ (gitignored) can't end up in a build anyone
# can download. The build ships with the demo song only; songs come in with Import.
# Commit first: uncommitted changes aren't in the build.
#
# Needs: the App Store Connect API key in ~/.appstoreconnect (config.json + private_keys/),
# the local "Apple Distribution" cert, and the profile in ExportOptions-AppStore.plist.
# More in native/README.md -> TestFlight.
set -euo pipefail
cd "$(dirname "$0")"
HERE=$(pwd)
command -v xcodegen >/dev/null || { echo "needs xcodegen: brew install xcodegen"; exit 1; }
[[ -z "$(git status --porcelain -- .)" ]] || echo "note: uncommitted changes in native/ are NOT in this build"

CFG="$HOME/.appstoreconnect/config.json"
KEY_ID=$(plutil -extract key_id raw "$CFG")
ISSUER_ID=$(plutil -extract issuer_id raw "$CFG")
KEY_PATH="$HOME/.appstoreconnect/private_keys/AuthKey_${KEY_ID}.p8"

BUILD=$(date +%Y%m%d%H%M)          # always increasing, never collides with an earlier upload
OUT="${TMPDIR:-/tmp}/oo-rehearsal-testflight"
rm -rf "$OUT" && mkdir -p "$OUT/src"
ROOT=$(git rev-parse --show-toplevel)
git -C "$ROOT" archive HEAD | tar -x -C "$OUT/src"
[[ ! -e "$OUT/src/charts/songs.js" && ! -e "$OUT/src/midi" ]] || { echo "ERROR: songs in the export"; exit 1; }

echo "==> Archiving build $BUILD ($(git rev-parse --short HEAD))"
cd "$OUT/src/native"
# Drop the band's song resources (songs.js, midi/) from this copy's project: they aren't
# in the export, and "optional" in project.yml still leaves a reference Xcode can't copy.
python3 -I - project.yml <<'PY'
import sys
lines, out, skip = open(sys.argv[1]).read().split("\n"), [], None
for l in lines:
    ind = len(l) - len(l.lstrip())
    if skip is not None:
        if l.strip() and ind > skip and not l.lstrip().startswith("- "): continue
        skip = None
    if l.lstrip().startswith("- path: ../charts/songs.js") or l.lstrip().startswith("- path: ../midi"):
        skip = ind; continue
    out.append(l)
open(sys.argv[1], "w").write("\n".join(out))
PY
! grep -qE "charts/songs\.js|\.\./midi" project.yml || { echo "ERROR: song resources still in project.yml"; exit 1; }
xcodegen generate --quiet
xcodebuild -project OORehearsal.xcodeproj -scheme OORehearsal-iOS -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$OUT/OORehearsal.xcarchive" \
  -allowProvisioningUpdates -authenticationKeyPath "$KEY_PATH" \
  -authenticationKeyID "$KEY_ID" -authenticationKeyIssuerID "$ISSUER_ID" \
  CURRENT_PROJECT_VERSION="$BUILD" archive | tail -2

echo "==> Uploading"
# System PATH only: Homebrew's rsync 3.x breaks Xcode's IPA packaging ("Copy failed").
PATH=/usr/bin:/bin:/usr/sbin:/sbin xcodebuild -exportArchive \
  -archivePath "$OUT/OORehearsal.xcarchive" \
  -exportOptionsPlist "$HERE/ExportOptions-AppStore.plist" \
  -exportPath "$OUT/export" \
  -authenticationKeyPath "$KEY_PATH" -authenticationKeyID "$KEY_ID" -authenticationKeyIssuerID "$ISSUER_ID" \
  | grep -v "Waiting for" | tail -4

echo "==> Uploaded build $BUILD. Processing takes ~5-15 min, then it shows in TestFlight."
