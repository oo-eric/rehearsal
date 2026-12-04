#!/bin/bash
# Archive the app and upload it to App Store Connect (TestFlight, then the App Store).
#   ./testflight.sh        iPad/iPhone
#   ./testflight.sh mac    Mac (sandboxed, for TestFlight on the Mac and the Mac App Store)
#
# Builds from a clean export of the last commit (git archive HEAD), never the working
# tree, so the band's songs.js and midi/ (gitignored) can't end up in a build anyone
# can download. The build ships with the demo song only; songs come in with Import.
# Commit first: uncommitted changes aren't in the build.
#
# Needs: the App Store Connect API key in ~/.appstoreconnect (config.json + private_keys/),
# the local "Apple Distribution" cert, and the profile in ExportOptions-AppStore.plist
# (iOS) or ExportOptions-MacAppStore.plist plus the Mac installer cert (Mac).
# More in native/README.md -> TestFlight.
set -euo pipefail
cd "$(dirname "$0")"
HERE=$(pwd)

case "${1:-ios}" in
  ios) SCHEME=OORehearsal-iOS;   DEST='generic/platform=iOS'
       EXPORT_OPTIONS=ExportOptions-AppStore.plist;    EXTRA=() ;;
  mac) SCHEME=OORehearsal-macOS; DEST='generic/platform=macOS'
       EXPORT_OPTIONS=ExportOptions-MacAppStore.plist
       # The Mac target signs ad-hoc for the band's own builds. The store build needs the
       # sandbox, so the archive carries the App Store entitlements; export re-signs it.
       EXTRA=(CODE_SIGN_ENTITLEMENTS=macOS/AppStore.entitlements) ;;
  *) echo "usage: $0 [ios|mac]" >&2; exit 1 ;;
esac
command -v xcodegen >/dev/null || { echo "needs xcodegen: brew install xcodegen"; exit 1; }
[[ -z "$(git status --porcelain -- .)" ]] || echo "note: uncommitted changes in native/ are NOT in this build"

CFG="$HOME/.appstoreconnect/config.json"
KEY_ID=$(plutil -extract key_id raw "$CFG")
ISSUER_ID=$(plutil -extract issuer_id raw "$CFG")
KEY_PATH="$HOME/.appstoreconnect/private_keys/AuthKey_${KEY_ID}.p8"

BUILD=$(date +%Y%m%d%H%M)          # always increasing, never collides with an earlier upload
OUT="${TMPDIR:-/tmp}/oo-rehearsal-testflight-${1:-ios}"
rm -rf "$OUT" && mkdir -p "$OUT/src"
ROOT=$(git rev-parse --show-toplevel)
git -C "$ROOT" archive HEAD | tar -x -C "$OUT/src"
[[ ! -e "$OUT/src/charts/songs.js" && ! -e "$OUT/src/midi" ]] || { echo "ERROR: songs in the export"; exit 1; }

echo "==> Archiving ${1:-ios} build $BUILD ($(git rev-parse --short HEAD))"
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
xcodebuild -project OORehearsal.xcodeproj -scheme "$SCHEME" -configuration Release \
  -destination "$DEST" -archivePath "$OUT/OORehearsal.xcarchive" \
  -allowProvisioningUpdates -authenticationKeyPath "$KEY_PATH" \
  -authenticationKeyID "$KEY_ID" -authenticationKeyIssuerID "$ISSUER_ID" \
  CURRENT_PROJECT_VERSION="$BUILD" ${EXTRA[@]+"${EXTRA[@]}"} archive | tail -2

if [[ "${1:-ios}" == mac ]]; then
  # Never upload an unsandboxed Mac build: App Store review rejects it, and a sandboxed
  # copy is what moves the band computer's songs (container-migration.plist).
  APPX="$OUT/OORehearsal.xcarchive/Products/Applications/OO Rehearsal.app"
  codesign -d --entitlements - "$APPX" 2>/dev/null | grep -q app-sandbox \
    || { echo "ERROR: archived Mac app isn't sandboxed"; exit 1; }
  [[ -f "$APPX/Contents/Resources/container-migration.plist" ]] \
    || { echo "ERROR: container-migration.plist missing from the Mac app"; exit 1; }
  echo "    sandboxed, migration file present, archs: $(lipo -archs "$APPX/Contents/MacOS/OO Rehearsal")"
fi

echo "==> Uploading"
# System PATH only: Homebrew's rsync 3.x breaks Xcode's IPA packaging ("Copy failed").
PATH=/usr/bin:/bin:/usr/sbin:/sbin xcodebuild -exportArchive \
  -archivePath "$OUT/OORehearsal.xcarchive" \
  -exportOptionsPlist "$HERE/$EXPORT_OPTIONS" \
  -exportPath "$OUT/export" \
  -authenticationKeyPath "$KEY_PATH" -authenticationKeyID "$KEY_ID" -authenticationKeyIssuerID "$ISSUER_ID" \
  | grep -v "Waiting for" | tail -4

echo "==> Uploaded build $BUILD. Processing takes ~5-15 min, then it shows in TestFlight."
