#!/bin/bash
# Every build product and capture lives on the T7, never in the repo or on the internal disk.
#   ./dev.sh test            headless simulation tests (macOS)
#   ./dev.sh run [args]      build, install and launch in the booted simulator
#   ./dev.sh shot name       screenshot to the T7
#   ./dev.sh device          build for a connected iPhone (set DEVICE=<id>)
set -euo pipefail
cd "$(dirname "$0")"
T7="${DARTS_T7:-/Volumes/DartsT7}"
if [ ! -d "$T7" ]; then
  hdiutil attach -nobrowse "/Volumes/T7 Shield/DartsT7.sparsebundle" >/dev/null || { echo "Plug in the T7, or set DARTS_T7 to another folder."; exit 1; }
fi
mkdir -p "$T7"/{spm,DerivedData,captures}
APP=com.onpar.dartsroyale
# Simulators live on the T7 too. SIM=se picks the small phone, SIM=ipad an iPad.
SIMS="$T7/sims"
sim() { xcrun simctl --set "$SIMS" "$@"; }
DEV="$(cat "$SIMS/$(case "${SIM:-17}" in (se) echo b;; (ipad) echo c;; (*) echo a;; esac).id" 2>/dev/null || true)"
if [ ! -f "$SIMS/a.id" ] && [ "${1:-run}" != test ]; then
  mkdir -p "$SIMS"; RT=$(xcrun simctl list runtimes | grep -o 'com.apple.CoreSimulator.SimRuntime.iOS[^ ]*' | tail -1)
  sim create darts-17 "iPhone 17 Pro" "$RT" > "$SIMS/a.id"; sim create darts-se "iPhone SE (3rd generation)" "$RT" > "$SIMS/b.id"; sim create darts-ipad "iPad Pro 11-inch (M4)" "$RT" > "$SIMS/c.id"
  DEV="$(cat "$SIMS/a.id")"
fi
boot() { sim boot "$DEV" 2>/dev/null || true; sim bootstatus "$DEV" >/dev/null; }
CONFIG="${CONFIG:-Release}"
gen() { xcodegen generate --quiet; }
case "${1:-run}" in
  test) shift; swift test --parallel -c release -Xswiftc -enable-testing --scratch-path "$T7/spm" "$@" ;;
  build) gen; xcodebuild -project DartsRoyale.xcodeproj -scheme DartsRoyale -configuration "$CONFIG" -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' ARCHS=arm64 -derivedDataPath "$T7/DerivedData" -quiet build ;;
  install) boot; sim install "$DEV" "$T7/DerivedData/Build/Products/$CONFIG-iphonesimulator/DartsRoyale.app" ;;
  launch) shift; sim launch --terminate-running-process "$DEV" $APP "$@" ;;
  run) shift || true; "$0" build; "$0" install; "$0" launch "$@" ;;
  shot) sim io "$DEV" screenshot "$T7/captures/$2.png" >/dev/null 2>&1
    sips -Z 1400 "$T7/captures/$2.png" >/dev/null; echo "$T7/captures/$2.png" ;;
  look) n=$2; w=$3; shift 3; sim launch --terminate-running-process "$DEV" $APP "$@" >/dev/null; sleep "$w"; "$0" shot "$n" ;;
  device) gen; xcodebuild -project DartsRoyale.xcodeproj -scheme DartsRoyale -configuration "$CONFIG" -destination "id=$DEVICE" -derivedDataPath "$T7/DerivedData" -allowProvisioningUpdates -quiet build
    xcrun devicectl device install app --device "$DEVICE" "$T7/DerivedData/Build/Products/$CONFIG-iphoneos/DartsRoyale.app" ;;
esac
