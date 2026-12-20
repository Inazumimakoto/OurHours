#!/usr/bin/env bash
# Capture only the Debug demo scenes on a disposable simulator. No personal data is used.
set -euo pipefail

if [[ $# != 3 || ! -d "$1" ]]; then
  echo "Usage: $0 /path/to/Debug-iphonesimulator/OurHours.app ja|zh-Hant /path/to/raw-dir" >&2
  exit 1
fi
app="$1"
language="$2"
output="$3"
case "$language" in
  ja) region=ja_JP ;;
  zh-Hant) region=zh_TW ;;
  *) echo "Unsupported language: $language" >&2; exit 1 ;;
esac
bundle=$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$app/Info.plist")
if [[ "$bundle" != io.github.inazumimakoto.OurHours.dev ]]; then
  echo "Use a Debug simulator build with the screenshot demo enabled." >&2
  exit 1
fi

mkdir -p "$output"
device=$(xcrun simctl create "OurHours Store $language" com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro-Max)
cleanup() {
  xcrun simctl shutdown "$device" >/dev/null 2>&1 || true
  xcrun simctl delete "$device"
}
trap cleanup EXIT
xcrun simctl bootstatus "$device" -b
xcrun simctl ui "$device" appearance light
xcrun simctl status_bar "$device" override --time '9:41' --batteryState charged --batteryLevel 100 \
  --cellularMode active --cellularBars 4 --wifiBars 3
xcrun simctl install "$device" "$app"
# First-boot system banners can cover the navigation bar on a fresh device.
sleep 35
for scene in home calendar couple conquest map gallery customizer dayDetail pairing; do
  xcrun simctl launch --terminate-running-process "$device" "$bundle" \
    -AppleLanguages "($language)" -AppleLocale "$region" -OURHOURS_SCREENSHOT_SCENE "$scene"
  # Demo initialization and MapKit tiles can take longer on a busy simulator.
  # Reject the solid launch screen and a bare map before accepting a frame.
  case "$scene" in
    home|map|conquest) sleep 12 ;;
    *) sleep 7 ;;
  esac
  image="$output/raw_$scene.png"
  for attempt in {1..8}; do
    xcrun simctl io "$device" screenshot --type=png "$image"
    if python3 - "$image" <<'PYTHON'
from PIL import Image, ImageStat
import sys

with Image.open(sys.argv[1]) as image:
    w, h = image.size
    area = image.convert("L").crop((w // 10, h // 5, w * 9 // 10, h * 4 // 5))
    sys.exit(0 if ImageStat.Stat(area).stddev[0] > 8 else 1)
PYTHON
    then
      # The first nonblank frame can still precede a sheet presentation.
      sleep 4
      xcrun simctl io "$device" screenshot --type=png "$image"
      break
    fi
    if [ "$attempt" -eq 8 ]; then
      echo "Scene $scene did not finish loading." >&2
      exit 1
    fi
    sleep 3
  done
done
