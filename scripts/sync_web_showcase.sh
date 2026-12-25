#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MOBILE_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
TARGET_WEB_DIR="${PILLNOTEWEB_DIR:-$MOBILE_ROOT/../pillnoteweb}"
VERSION_OVERRIDE="${SHOWCASE_APP_VERSION:-}"

usage() {
  cat <<'EOF'
Usage: ./scripts/sync_web_showcase.sh [options]

Records the real Flutter app walk-throughs from pillnote as video clips and
syncs showcase.json plus clip assets directly into pillnoteweb.

Options:
  --target <dir>     Path to pillnoteweb repository (default: ../pillnoteweb)
  --version <ver>    Override app version written to showcase.json
  -h, --help         Show this help
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --target)
      [[ $# -ge 2 && -n "$2" ]] || { usage >&2; exit 1; }
      TARGET_WEB_DIR="$2"
      shift 2
      ;;
    --version)
      [[ $# -ge 2 && -n "$2" ]] || { usage >&2; exit 1; }
      VERSION_OVERRIDE="$2"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      usage >&2
      exit 1
      ;;
  esac
done

if [[ ! -f "$TARGET_WEB_DIR/package.json" || ! -f "$TARGET_WEB_DIR/src/LandingHero.tsx" ]]; then
  echo "Target pillnoteweb directory not found: $TARGET_WEB_DIR" >&2
  exit 1
fi
TARGET_WEB_DIR="$(cd "$TARGET_WEB_DIR" && pwd)"

FLUTTER_BIN="${FLUTTER_BIN:-}"
if [[ -z "$FLUTTER_BIN" ]]; then
  if command -v flutter >/dev/null 2>&1; then
    FLUTTER_BIN="$(command -v flutter)"
  elif [[ -x "$HOME/flutter/bin/flutter" ]]; then
    FLUTTER_BIN="$HOME/flutter/bin/flutter"
  else
    echo "flutter executable not found in PATH or \$HOME/flutter/bin/flutter" >&2
    exit 1
  fi
fi

if ! command -v ffmpeg >/dev/null 2>&1; then
  echo "ffmpeg is required to encode showcase clips." >&2
  exit 1
fi

APP_VERSION="$VERSION_OVERRIDE"
if [[ -z "$APP_VERSION" ]]; then
  APP_VERSION="$(sed -n 's/^version:[[:space:]]*\([^+[:space:]]*\).*/\1/p' "$MOBILE_ROOT/pubspec.yaml" | head -n 1)"
  APP_VERSION="${APP_VERSION:-1.0.0}"
fi

SOURCE_COMMIT="$(git -C "$MOBILE_ROOT" rev-parse HEAD)"
STAGING_DIR="$(mktemp -d "${TMPDIR:-/tmp}/pillnote-showcase-sync.XXXXXX")"
trap 'rm -rf "$STAGING_DIR"' EXIT

echo "Recording PillNote showcase clips (v${APP_VERSION}, ${SOURCE_COMMIT})..."
(
  cd "$MOBILE_ROOT"
  SHOWCASE_OUT_DIR="$STAGING_DIR" \
  SHOWCASE_APP_VERSION="$APP_VERSION" \
  SHOWCASE_SOURCE_COMMIT="$SOURCE_COMMIT" \
  "$FLUTTER_BIN" test test/showcase/showcase_capture_test.dart
)

if [[ ! -f "$STAGING_DIR/showcase.json" ]]; then
  echo "Expected showcase.json was not generated." >&2
  exit 1
fi

DEST_MANIFEST="$TARGET_WEB_DIR/src/generated/showcase.json"
shopt -s nullglob
DEST_CLIPS="$TARGET_WEB_DIR/public/showcase/clips"
clips=("$STAGING_DIR"/clips/*.mp4)
if [[ ${#clips[@]} -eq 0 ]]; then
  echo "No showcase clips were generated." >&2
  exit 1
fi
mkdir -p "$DEST_CLIPS"
rm -f -- "$DEST_CLIPS"/*.mp4 "$DEST_CLIPS"/*.jpg
cp "$STAGING_DIR"/clips/*.mp4 "$STAGING_DIR"/clips/*.jpg "$DEST_CLIPS/"

mkdir -p "$(dirname "$DEST_MANIFEST")"
cp "$STAGING_DIR/showcase.json" "$DEST_MANIFEST"
rm -rf -- "$TARGET_WEB_DIR/public/showcase/screens"

TOTAL_SIZE="$(du -sh "$DEST_CLIPS" | awk '{print $1}')"
echo "Synced ${#clips[@]} clips (${TOTAL_SIZE}) and showcase.json -> ${TARGET_WEB_DIR}"
