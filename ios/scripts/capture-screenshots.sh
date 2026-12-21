#!/usr/bin/env bash
# Capture App Store screenshots (5 screens × 6 languages) on an iPhone 6.9" simulator.
#
# Usage (macOS + Xcode):
#   ./ios/scripts/capture-screenshots.sh
#   ./ios/scripts/capture-screenshots.sh --lang en,ru
#
# Output:
#   ios/build-screenshots/<lang>/{1-main-live,2-subtitle-region,3-character-voices,4-provider-settings,5-language-settings}.png
#   Each PNG is resized/verified to 1320×2868.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
APP_DIR="$ROOT/ios/GameVoiceApp"
OUT_ROOT="$ROOT/ios/build-screenshots"
DERIVED="$(mktemp -d /tmp/gamevoice-screenshots.XXXXXX)"
RESULT_ROOT="$(mktemp -d /tmp/gamevoice-xcresults.XXXXXX)"
LANGS=(en ru es fr zh-Hans ar)
ONLY_LANGS=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --lang|--langs)
      ONLY_LANGS="$2"; shift 2 ;;
    -h|--help)
      sed -n '2,12p' "$0"; exit 0 ;;
    *)
      echo "Unknown arg: $1" >&2; exit 2 ;;
  esac
done

if [[ -n "$ONLY_LANGS" ]]; then
  IFS=',' read -r -a LANGS <<< "$ONLY_LANGS"
fi

cleanup() {
  rm -rf "$DERIVED" "$RESULT_ROOT" 2>/dev/null || true
}
trap cleanup EXIT

apple_locale_for() {
  case "$1" in
    en) echo "en_US" ;;
    ru) echo "ru_RU" ;;
    es) echo "es_ES" ;;
    fr) echo "fr_FR" ;;
    zh-Hans) echo "zh_CN" ;;
    ar) echo "ar_SA" ;;
    *) echo "$1" ;;
  esac
}

echo "==> Selecting iPhone Pro Max (6.9\") simulator"
SIM_LINE="$(xcrun simctl list devices available -j | python3 "$ROOT/ios/scripts/pick_promax_simulator.py")"
SIM_NAME="${SIM_LINE%%$'\t'*}"
SIM_UDID="${SIM_LINE#*$'\t'}"
echo "Using simulator: $SIM_NAME ($SIM_UDID)"
DEST="platform=iOS Simulator,id=$SIM_UDID"

echo "==> Booting simulator"
xcrun simctl boot "$SIM_UDID" 2>/dev/null || true
xcrun simctl bootstatus "$SIM_UDID" -b

echo "==> Status bar override (9:41, full battery)"
xcrun simctl status_bar "$SIM_UDID" override \
  --time "9:41" \
  --batteryState charged \
  --batteryLevel 100 \
  --cellularMode active \
  --cellularBars 4 \
  --wifiBars 3 \
  --dataNetwork wifi || true

echo "==> Export localizations + xcodegen"
python3 "$ROOT/ios/scripts/export_localizations.py"
(cd "$APP_DIR" && xcodegen generate --spec project.yml)

mkdir -p "$OUT_ROOT"
rm -rf "${OUT_ROOT:?}"/*

EXPECTED=(
  1-main-live
  2-subtitle-region
  3-character-voices
  4-provider-settings
  5-language-settings
)

for lang in "${LANGS[@]}"; do
  echo ""
  echo "======== Language: $lang ========"
  locale="$(apple_locale_for "$lang")"
  result="$RESULT_ROOT/${lang}.xcresult"
  rm -rf "$result"

  # Inherited by the XCTest process (read in ScreenshotCaptureTests.setUp).
  export SCREENSHOT_UI_LANG="$lang"
  export SCREENSHOT_APPLE_LANG="$lang"
  export SCREENSHOT_APPLE_LOCALE="$locale"

  set -o pipefail
  if command -v xcpretty >/dev/null 2>&1; then
    xcodebuild test \
      -project "$APP_DIR/GameVoiceApp.xcodeproj" \
      -scheme GameVoiceScreenshots \
      -sdk iphonesimulator \
      -destination "$DEST" \
      -configuration Debug \
      -derivedDataPath "$DERIVED" \
      -resultBundlePath "$result" \
      -parallel-testing-enabled NO \
      CODE_SIGNING_ALLOWED=NO \
      CODE_SIGN_IDENTITY="" \
      DEVELOPMENT_TEAM="" \
      | tee "$RESULT_ROOT/${lang}.log" \
      | xcpretty --color
  else
    xcodebuild test \
      -project "$APP_DIR/GameVoiceApp.xcodeproj" \
      -scheme GameVoiceScreenshots \
      -sdk iphonesimulator \
      -destination "$DEST" \
      -configuration Debug \
      -derivedDataPath "$DERIVED" \
      -resultBundlePath "$result" \
      -parallel-testing-enabled NO \
      CODE_SIGNING_ALLOWED=NO \
      CODE_SIGN_IDENTITY="" \
      DEVELOPMENT_TEAM="" \
      | tee "$RESULT_ROOT/${lang}.log"
  fi

  if [[ ! -d "$result" ]]; then
    echo "ERROR: missing xcresult for $lang" >&2
    exit 1
  fi

  lang_out="$OUT_ROOT/$lang"
  mkdir -p "$lang_out"
  python3 "$ROOT/ios/scripts/extract_screenshot_attachments.py" \
    --xcresult "$result" \
    --out "$lang_out" \
    --width 1320 \
    --height 2868

  for name in "${EXPECTED[@]}"; do
    if [[ ! -f "$lang_out/${name}.png" ]]; then
      echo "ERROR: missing $lang_out/${name}.png" >&2
      exit 1
    fi
  done
  echo "OK: $lang → $(ls "$lang_out" | wc -l | tr -d ' ') PNGs"
done

echo ""
echo "==> Clearing status bar override"
xcrun simctl status_bar "$SIM_UDID" clear || true

COUNT="$(find "$OUT_ROOT" -name '*.png' | wc -l | tr -d ' ')"
echo "Done. $COUNT PNGs under $OUT_ROOT"
echo "Simulator used: $SIM_NAME ($SIM_UDID)"
