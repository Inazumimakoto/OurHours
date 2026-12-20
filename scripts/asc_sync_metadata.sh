#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_ID="${ASC_APP_ID:-6837734308}"
VERSION="1.2.1"
DRY_RUN=false
SKIP_SCREENSHOTS=false
INCLUDE_61=false
LOCALE=all

while [ "$#" -gt 0 ]; do
  case "$1" in
    --app)
      APP_ID="${2:?missing --app value}"
      shift 2
      ;;
    --version)
      VERSION="${2:?missing --version value}"
      shift 2
      ;;
    --locale)
      LOCALE="${2:?missing --locale value}"
      shift 2
      ;;
    --dry-run)
      DRY_RUN=true
      shift
      ;;
    --skip-screenshots)
      SKIP_SCREENSHOTS=true
      shift
      ;;
    --include-61)
      INCLUDE_61=true
      shift
      ;;
    -h|--help)
      cat <<'USAGE'
Usage: ./scripts/asc_sync_metadata.sh [options]

Options:
  --app <id>           App Store Connect App ID (default: 6837734308 or $ASC_APP_ID)
  --version <ver>      Target iOS App Store version (default: 1.2.1)
  --locale <locale>    Limit metadata and screenshots to ja, en-US or zh-Hant (default: all)
  --dry-run            Validate locally and preview metadata/screenshot changes without mutating ASC
  --skip-screenshots   Push app-info and version localization metadata only
  --include-61         Also upload 6.3-inch (APP_IPHONE_61, 1206x2622) screenshots after APP_IPHONE_67
USAGE
      exit 0
      ;;
    *)
      echo "Unknown argument: $1" >&2
      exit 1
      ;;
  esac
done

# Only stage app-info for languages shipped by this version. Earlier drafts
# must not acquire a new locale when a future version adds one.
SOURCE_META="$ROOT/AppStoreAssets/metadata"
META_DIR="$(mktemp -d "${TMPDIR:-/tmp}/ourhours-asc.XXXXXXXX")"
trap 'rm -rf "$META_DIR"' EXIT
if [[ ! "$VERSION" =~ ^[0-9]+(\.[0-9]+){0,2}$ || ! -d "$SOURCE_META/version/$VERSION" ]]; then
  echo "No checked-in metadata for version $VERSION" >&2
  exit 1
fi
mkdir -p "$META_DIR/app-info" "$META_DIR/version/$VERSION"
locales=()
for file in "$SOURCE_META/version/$VERSION/"*.json; do
  name="$(basename "$file" .json)"
  if [ "$LOCALE" != all ] && [ "$LOCALE" != "$name" ]; then
    continue
  fi
  case "$name" in
    ja|en-US|zh-Hant) locales+=("$name") ;;
    *) echo "No screenshot mapping for locale $name" >&2; exit 1 ;;
  esac
  cp "$file" "$META_DIR/version/$VERSION/"
  cp "$SOURCE_META/app-info/$name.json" "$META_DIR/app-info/"
done
if [ "${#locales[@]}" -eq 0 ]; then
  echo "No metadata for locale $LOCALE in version $VERSION" >&2
  exit 1
fi

# en-US retains the existing Japanese screenshot set. Never fall back for zh-Hant.
screenshot_root() {
  case "$1" in
    ja|en-US) echo "$ROOT/AppStoreAssets" ;;
    zh-Hant) echo "$ROOT/AppStoreAssets/zh-Hant" ;;
  esac
}

if ! command -v asc >/dev/null 2>&1; then
  echo "Error: 'asc' CLI not found. Install via: brew install asc" >&2
  exit 1
fi

echo "=== 1/4 Offline & Asset Validation ($VERSION) ==="
asc metadata validate --dir "$META_DIR" --version "$VERSION" --check-urls --output table
if [ "$SKIP_SCREENSHOTS" = false ]; then
  for locale in "${locales[@]}"; do
    dir="$(screenshot_root "$locale")"
    asc screenshots validate --path "$dir/screenshots" --device-type APP_IPHONE_67 --output table
    if [ "$INCLUDE_61" = true ]; then
      asc screenshots validate --path "$dir/screenshots_1206x2622" --device-type APP_IPHONE_61 --output table
    fi
  done
fi

echo "=== 2/4 App Store Connect Auth Check ==="
AUTH_JSON="$(asc auth status --output json)"
if ! python3 -c '
import json, sys
data = json.loads(sys.stdin.read())
ok = bool(data.get("credentials")) or bool(data.get("environmentCredentialsComplete"))
sys.exit(0 if ok else 1)
' <<<"$AUTH_JSON"; then
  cat >&2 <<'AUTH_ERR'
Error: asc CLI に App Store Connect API キーが未登録です。
以下を実行して API キーを登録してから再実行してください:

  asc auth login \
    --name "default" \
    --key-id "<YOUR_KEY_ID>" \
    --issuer-id "<YOUR_ISSUER_ID>" \
    --private-key "/path/to/AuthKey_<YOUR_KEY_ID>.p8" \
    --network

詳細: https://appstoreconnect.apple.com/access/integrations/api
AUTH_ERR
  exit 1
fi

echo "=== 3/4 Ensure Version $VERSION & Push Metadata ==="
if [ "$DRY_RUN" = true ]; then
  asc metadata push \
    --app "$APP_ID" \
    --version "$VERSION" \
    --platform IOS \
    --dir "$META_DIR" \
    --if-exists update \
    --dry-run \
    --output table
else
  asc versions create \
    --app "$APP_ID" \
    --version "$VERSION" \
    --platform IOS \
    --if-exists skip \
    --output table

  asc metadata push \
    --app "$APP_ID" \
    --version "$VERSION" \
    --platform IOS \
    --dir "$META_DIR" \
    --if-exists update \
    --output table
fi

if [ "$SKIP_SCREENSHOTS" = true ]; then
  echo "=== 4/4 Screenshot Upload Skipped (--skip-screenshots) ==="
  exit 0
fi

echo "=== 4/4 Upload Localized Screenshots ==="
upload_set() {
  local locale="$1"
  local device_type="$2"
  local dir="$3"
  if [ "$DRY_RUN" = true ]; then
    asc screenshots upload \
      --app "$APP_ID" \
      --version "$VERSION" \
      --platform IOS \
      --locale "$locale" \
      --path "$dir" \
      --device-type "$device_type" \
      --replace \
      --dry-run \
      --output table
  else
    asc screenshots upload \
      --app "$APP_ID" \
      --version "$VERSION" \
      --platform IOS \
      --locale "$locale" \
      --path "$dir" \
      --device-type "$device_type" \
      --replace \
      --confirm \
      --output table
  fi
}

for locale in "${locales[@]}"; do
  dir="$(screenshot_root "$locale")"
  upload_set "$locale" "APP_IPHONE_67" "$dir/screenshots"
  if [ "$INCLUDE_61" = true ]; then
    upload_set "$locale" "APP_IPHONE_61" "$dir/screenshots_1206x2622"
  fi
done

echo "Done! App Store Connect metadata & screenshots synced for v$VERSION (app $APP_ID)."
